defmodule MediaCentaur.Playback.Transport.Remote.Channel do
  @moduledoc """
  The player channel's protocol, as functions over the state of the
  process that owns the WebSocket (`MediaCentaurWeb.PlayerSocket`, which
  delegates every callback here and only speaks frames).

  One channel per connected remote player (`PlayerRegistry`). Frames carry
  mpv IPC JSON objects, one per text frame, both ways:

    * **Inbound** — an object with a `request_id` the channel asked for
      answers the waiting caller (`request/3`, used by recovery); any other
      object is an mpv event or an unsolicited reply and goes to the
      attached session's transport as `{:transport, {:remote, {:message, object}}}`.
    * **Inbound, the app's log** — a `log-message` event whose `prefix`
      is `app` is a line of the app's own log (its page loads, its
      channel's connects and failures), not mpv's: it is logged here at
      info under `:playback`, whatever level the app gave it, so a
      device's trouble never opens a Status issue by itself and is still
      on the host when the device's own log is gone.
    * **Outbound** — `push/2` sends a command; the session's
      `Transport.Remote` is the usual caller.

  A session **attaches** to the channel (`attach/2`) to receive its events
  and is told when the channel goes (`{:channel_down, reason}`); a new
  channel for a player with a live session announces itself to that
  session (`{:channel_up, pid, media_urls}`) so the transport reattaches. A new
  channel for a player no session holds may belong to an mpv that
  outlived its session (a host restart), so `connect/2` asks it through
  `Sessions.recover/1`, off this process.

  Connection: the channel is the player's connection. `connect/2` and
  `closed/2` announce it on `playback:connections`
  (`Playback.subscribe_connections/0`).

  One channel per player is the host's rule and the app's: the newer
  connection evicts the older (`replace/1`), and a channel evicted within
  `@rival_window_ms` of connecting logs a warning, which Status shows as an
  issue: two connections are open as one player.

  Liveness: the handler pings on an interval; a client whose
  last pong is older than `pong_grace_ms/0` at the next ping is closed.

  The pairing is the channel's admission, so the channel ends when the
  pairing does: the socket, the gate's enforcement point for the channel
  (ADR-079), hears its player's removal and calls `removed/1`, which
  tells the device's mpv `stop` and closes the channel `{:shutdown, :removed}`
  — a final reason, which `Transport.Remote` turns into the viewing's end
  rather than a reattach window. The remote players feature turning off
  ends the channel the same way. The channel itself knows nothing of
  Players: Playback takes a player as a value.
  """

  require MediaCentaur.Log, as: Log

  alias MediaCentaur.Format
  alias MediaCentaur.Playback.Events
  alias MediaCentaur.Playback.Events.PlayerConnectionChanged
  alias MediaCentaur.Playback.Transport.Remote.PlayerRegistry
  alias MediaCentaur.Playback.{SessionRegistry, Sessions}

  @ping_interval_ms 15_000
  @pong_grace_ms 30_000
  @rival_window_ms 5_000
  @app_log_prefix "app"
  @app_log_text_limit 500

  defstruct [
    :player_id,
    session: nil,
    session_ref: nil,
    pending: %{},
    next_request_id: 1,
    last_pong_at: nil,
    connected_at: nil
  ]

  @type t :: %__MODULE__{}
  @type frame :: {:text, String.t()} | {:ping, binary()}
  @type outcome ::
          {:ok, t()}
          | {:push, frame(), t()}
          | {:stop, term(), t()}
          | {:stop, term(), {1000, String.t()}, [frame()], t()}

  def pong_grace_ms, do: @pong_grace_ms

  # --- The handler's side ---

  @doc """
  Opens the channel for `player_id` from the calling process: registers it,
  schedules the first ping, and tells the player's live sessions, if any,
  that their channel is up — or, with none, has the player asked what it
  plays (`Sessions.recover/1`, in a task: recovery waits on this channel's
  replies). A
  second channel for a player must evict the first with `replace/1`
  before connecting.
  """
  @spec connect(String.t(), PlayerRegistry.media_urls()) ::
          {:ok, t()} | {:error, {:already_registered, pid()}}
  def connect(player_id, media_urls) do
    with :ok <- PlayerRegistry.register(player_id, media_urls) do
      case SessionRegistry.on_player(player_id) do
        [] ->
          {:ok, _pid} =
            Task.Supervisor.start_child(MediaCentaur.TaskSupervisor, fn ->
              Sessions.recover(player_id)
            end)

        sessions ->
          for {_key, session} <- sessions do
            send(session, {:transport, {:remote, {:channel_up, self(), media_urls}}})
          end
      end

      Process.send_after(self(), {:channel, :ping}, @ping_interval_ms)
      Events.broadcast_connection(%PlayerConnectionChanged{player: player_id, connected: true})
      {:ok, %__MODULE__{player_id: player_id, last_pong_at: now(), connected_at: now()}}
    end
  end

  @doc "One text frame from the player."
  @spec frame_in(t(), binary()) :: outcome()
  def frame_in(state, text) do
    case Jason.decode(text) do
      {:ok, %{"request_id" => request_id} = object} when is_map_key(state.pending, request_id) ->
        {{from, ref}, pending} = Map.pop(state.pending, request_id)
        send(from, {ref, object})
        {:ok, %{state | pending: pending}}

      # The app's own log line, not mpv's: the host keeps it whether or
      # not a session holds the player.
      {:ok, %{"event" => "log-message", "prefix" => @app_log_prefix} = object} ->
        Log.info(:playback, app_log_line(state.player_id, object))
        {:ok, state}

      {:ok, object} when is_map(object) ->
        if state.session, do: send(state.session, {:transport, {:remote, {:message, object}}})
        {:ok, state}

      _malformed ->
        {:stop, :malformed_frame, state}
    end
  end

  @doc """
  The app's log line as the host logs it: whose it is, the level the app
  gave it and the device's clock when it was written, since a line written
  while the channel was down arrives when the next one opens.
  """
  @spec app_log_line(String.t(), map()) :: String.t()
  def app_log_line(player_id, object) do
    level = object |> Map.get("level", "info") |> to_string()
    text = object |> Map.get("text", "") |> to_string() |> String.slice(0, @app_log_text_limit)
    "player #{Format.short_id(player_id)} app (#{level}#{written_at(object)}): #{text}"
  end

  defp written_at(%{"time" => milliseconds}) when is_integer(milliseconds) do
    case DateTime.from_unix(milliseconds, :millisecond) do
      {:ok, datetime} -> ", " <> Calendar.strftime(datetime, "%H:%M:%S UTC")
      {:error, _reason} -> ""
    end
  end

  defp written_at(_object), do: ""

  @doc "A pong from the player."
  @spec pong(t()) :: t()
  def pong(state), do: %{state | last_pong_at: now()}

  @doc "A message delivered to the handler process."
  @spec handle_message(t(), term()) :: outcome() | :unhandled
  def handle_message(state, {:channel, {:attach, session}}) do
    if state.session_ref, do: Process.demonitor(state.session_ref, [:flush])
    {:ok, %{state | session: session, session_ref: Process.monitor(session)}}
  end

  def handle_message(%{session: session} = state, {:channel, {:detach, session}}) do
    if state.session_ref, do: Process.demonitor(state.session_ref, [:flush])
    {:ok, %{state | session: nil, session_ref: nil}}
  end

  def handle_message(state, {:channel, {:detach, _other}}), do: {:ok, state}

  def handle_message(state, {:channel, {:push, command}}) do
    {:push, {:text, Jason.encode!(%{"command" => command})}, state}
  end

  def handle_message(state, {:channel, {:request, from, ref, command}}) do
    request_id = state.next_request_id
    json = Jason.encode!(%{"command" => command, "request_id" => request_id})

    {:push, {:text, json},
     %{state | pending: Map.put(state.pending, request_id, {from, ref}), next_request_id: request_id + 1}}
  end

  def handle_message(state, {:channel, :ping}) do
    if now() - state.last_pong_at > @pong_grace_ms do
      {:stop, {:shutdown, :pong_overdue}, state}
    else
      Process.send_after(self(), {:channel, :ping}, @ping_interval_ms)
      {:push, {:ping, ""}, state}
    end
  end

  # A deliberate close is a shutdown, not a crash: the handler's exit must
  # not land in the error log as one, and the device must read a normal
  # close that names the reason, as on `removed/1`, not a server error (1011).
  #
  # A reconnecting app replaces a channel that had been up a while. One
  # replaced moments after it connected has a rival: two connections open
  # as one player, each evicting the other as it reconnects, so about half
  # of every viewing's commands reach the wrong one (a phone, 2026-12-04).
  # The warning names it; an app that takes `replaced` as final ends it.
  def handle_message(state, {:channel, :replaced}) do
    if now() - state.connected_at < @rival_window_ms do
      Log.warning(
        :playback,
        "player #{Format.short_id(state.player_id)}: its channel was replaced moments after it connected — " <>
          "two connections are open as this player and cut each other off; close and reopen the app on the device"
      )
    end

    {:stop, {:shutdown, :replaced}, {1000, "replaced"}, [], state}
  end

  def handle_message(%{session_ref: ref} = state, {:DOWN, ref, :process, _pid, _reason}),
    do: {:ok, %{state | session: nil, session_ref: nil}}

  def handle_message(_state, _message), do: :unhandled

  @doc """
  The channel's admission is gone, by removal or by the feature turning
  off: the device's mpv stops what it plays, the session is
  told why its channel goes (here, not in `closed/2`: the handler's
  terminate reason is the server's to wrap), and the channel closes for
  good. The socket calls this.
  """
  @spec removed(t()) :: outcome()
  def removed(state) do
    state = tell_session(state, {:shutdown, :removed})

    {:stop, {:shutdown, :removed}, {1000, "removed"}, [{:text, Jason.encode!(%{"command" => ["stop"]})}],
     state}
  end

  @doc """
  The channel is closing: its session, if any, is told, and the player's
  connection ends — unregistered here rather than at the process's exit,
  so a reader that hears the broadcast already reads it disconnected.
  """
  @spec closed(t(), term()) :: :ok
  def closed(state, reason) do
    _state = tell_session(state, reason)

    if PlayerRegistry.unregister(state.player_id),
      do:
        Events.broadcast_connection(%PlayerConnectionChanged{player: state.player_id, connected: false})

    :ok
  end

  # The attached session hears `{:channel_down, reason}` once and is let go.
  defp tell_session(%{session: nil} = state, _reason), do: state

  defp tell_session(%{session: session, session_ref: ref} = state, reason) do
    if ref, do: Process.demonitor(ref, [:flush])
    send(session, {:transport, {:remote, {:channel_down, reason}}})
    %{state | session: nil, session_ref: nil}
  end

  # --- Other processes' side ---

  @doc "Sends one IPC command down the channel. Fire and forget."
  @spec push(pid(), list()) :: :ok
  def push(channel, command) do
    send(channel, {:channel, {:push, command}})
    :ok
  end

  @doc "Sends one IPC command and waits for its reply object, correlated by `request_id`; a channel that goes meanwhile answers `:channel_down`."
  @spec request(pid(), list(), timeout()) :: {:ok, map()} | {:error, :timeout | :channel_down}
  def request(channel, command, timeout \\ 5_000) do
    ref = make_ref()
    monitor = Process.monitor(channel)
    send(channel, {:channel, {:request, self(), ref, command}})

    receive do
      {^ref, object} ->
        Process.demonitor(monitor, [:flush])
        {:ok, object}

      {:DOWN, ^monitor, :process, ^channel, _reason} ->
        {:error, :channel_down}
    after
      timeout ->
        Process.demonitor(monitor, [:flush])
        {:error, :timeout}
    end
  end

  @doc "Makes `session` the process the channel forwards mpv's objects to."
  @spec attach(pid(), pid()) :: :ok
  def attach(channel, session) do
    send(channel, {:channel, {:attach, session}})
    :ok
  end

  @doc "Undoes `attach/2`."
  @spec detach(pid(), pid()) :: :ok
  def detach(channel, session) do
    send(channel, {:channel, {:detach, session}})
    :ok
  end

  @doc "Closes an older channel for a player whose new one is connecting; waits for it to go."
  @spec replace(pid(), timeout()) :: :ok
  def replace(channel, timeout \\ 1_000) do
    ref = Process.monitor(channel)
    send(channel, {:channel, :replaced})

    receive do
      {:DOWN, ^ref, :process, ^channel, _reason} -> :ok
    after
      timeout ->
        Process.demonitor(ref, [:flush])
        :ok
    end
  end

  defp now, do: System.monotonic_time(:millisecond)
end
