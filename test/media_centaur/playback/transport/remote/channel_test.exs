defmodule MediaCentaur.Playback.Transport.Remote.ChannelTest do
  @moduledoc """
  The channel protocol over the handler's state, with the test process as
  the WebSocket owner: what a frame in does, what a message to the handler
  pushes, how requests correlate, and when liveness closes the channel.
  """

  use MediaCentaur.Case, async: false

  import MediaCentaur.TaskAwaits, only: [await_supervised_tasks: 0]

  alias MediaCentaur.Playback.Events
  alias MediaCentaur.Playback.Transport.Remote.Channel
  alias MediaCentaur.Playback.Transport.Remote.PlayerRegistry

  @media_urls %{for_file: &Function.identity/1, presence_id: &Function.identity/1}

  defp player_id, do: Ecto.UUID.generate()

  # No session holds the player, so connecting asks it what it plays over
  # this channel; this player plays nothing.
  defp connected(player_id \\ player_id()) do
    {:ok, state} = Channel.connect(player_id, @media_urls)
    assert_receive {:channel, {:request, _from, _ref, ["get_property", "path"]}} = message
    {:push, {:text, json}, state} = Channel.handle_message(state, message)
    %{"request_id" => request_id} = Jason.decode!(json)

    {:ok, state} =
      Channel.frame_in(
        state,
        Jason.encode!(%{"request_id" => request_id, "error" => "property unavailable"})
      )

    await_supervised_tasks()
    state
  end

  test "connect registers the caller as the player's channel; a second channel must evict the first" do
    player_id = player_id()
    _state = connected(player_id)
    assert {pid, media_urls} = PlayerRegistry.lookup(player_id)
    assert pid == self()
    assert media_urls == @media_urls
    assert player_id in PlayerRegistry.connected()

    other = Task.async(fn -> Channel.connect(player_id, @media_urls) end)
    assert {:error, {:already_registered, pid}} = Task.await(other)
    assert pid == self()
  end

  describe "a channel replaced" do
    import ExUnit.CaptureLog

    test "moments after it connected is a second app connected as the same player, and says so" do
      state = connected()

      log =
        capture_log(fn ->
          assert {:stop, {:shutdown, :replaced}, {1000, "replaced"}, [], _state} =
                   Channel.handle_message(state, {:channel, :replaced})
        end)

      assert log =~ "two connections are open as this player"
    end

    test "after it has been up a while is a reconnect, and says nothing" do
      state = connected()
      state = %{state | connected_at: state.connected_at - 60_000}

      log = capture_log(fn -> Channel.handle_message(state, {:channel, :replaced}) end)

      refute log =~ "two connections"
    end
  end

  test "replace closes the older channel as a deliberate close and waits for it to go" do
    player_id = player_id()
    test_process = self()

    older =
      spawn(fn ->
        {:ok, state} = Channel.connect(player_id, @media_urls)

        receive do
          {:channel, :replaced} = message ->
            send(test_process, {:replaced_outcome, Channel.handle_message(state, message)})
        end
      end)

    # The older process must have registered before the replacement.
    assert_eventually(fn -> match?({^older, _}, PlayerRegistry.lookup(player_id)) end)

    assert :ok = Channel.replace(older)
    refute Process.alive?(older)

    # The device reads a normal close that names the reason, not a server error.
    assert_received {:replaced_outcome, {:stop, {:shutdown, :replaced}, {1000, "replaced"}, [], _state}}
    # The recovery the older channel's connect started finds its channel gone.
    await_supervised_tasks()
  end

  test "a request to a channel that goes meanwhile answers channel_down, not a timeout" do
    channel = spawn(fn -> :ok end)
    assert Channel.request(channel, ["get_property", "path"], 5_000) == {:error, :channel_down}
  end

  test "an mpv object from the player reaches the attached session; none is dropped silently" do
    state = connected()
    object = %{"event" => "property-change", "name" => "pause", "data" => true}

    assert {:ok, state} = Channel.frame_in(state, Jason.encode!(object))
    refute_received {:transport, _}

    {:ok, state} = Channel.handle_message(state, {:channel, {:attach, self()}})
    assert {:ok, _state} = Channel.frame_in(state, Jason.encode!(object))
    assert_received {:transport, {:remote, {:message, ^object}}}
  end

  describe "the app's own log line" do
    @line %{
      "event" => "log-message",
      "prefix" => "app",
      "level" => "warn",
      "text" => "page failed: http://host.test:2160/ — net::ERR_ADDRESS_UNREACHABLE",
      "time" => 1_796_601_600_000
    }

    test "is the host's log to keep, not the session's event" do
      state = connected()
      {:ok, state} = Channel.handle_message(state, {:channel, {:attach, self()}})

      assert {:ok, _state} = Channel.frame_in(state, Jason.encode!(@line))
      refute_received {:transport, _}
    end

    test "reads as the player's, with the app's level and the device's clock" do
      player_id = "111380f1-0000-4000-8000-000000000000"

      assert Channel.app_log_line(player_id, @line) ==
               "player 111380f1 app (warn, 00:00:00 UTC): page failed: http://host.test:2160/ — net::ERR_ADDRESS_UNREACHABLE"
    end

    test "mpv's own log message is the session's event" do
      state = connected()
      {:ok, state} = Channel.handle_message(state, {:channel, {:attach, self()}})
      object = %{"event" => "log-message", "prefix" => "cplayer", "level" => "error", "text" => "failed"}

      assert {:ok, _state} = Channel.frame_in(state, Jason.encode!(object))
      assert_received {:transport, {:remote, {:message, ^object}}}
    end
  end

  test "a reply correlates to the request that asked for it" do
    state = connected()
    channel = self()

    requester = Task.async(fn -> Channel.request(channel, ["get_property", "path"], 1_000) end)

    assert_receive {:channel, {:request, _from, _ref, ["get_property", "path"]}} = message
    assert {:push, {:text, json}, state} = Channel.handle_message(state, message)
    assert %{"command" => ["get_property", "path"], "request_id" => request_id} = Jason.decode!(json)

    reply = %{"request_id" => request_id, "error" => "success", "data" => "/media/x"}
    assert {:ok, _state} = Channel.frame_in(state, Jason.encode!(reply))
    assert Task.await(requester) == {:ok, reply}
  end

  test "a request nobody answers times out" do
    channel = self()
    assert Channel.request(channel, ["get_property", "path"], 50) == {:error, :timeout}
  end

  test "push encodes one IPC command as one text frame" do
    state = connected()
    assert {:push, {:text, json}, _state} = Channel.handle_message(state, {:channel, {:push, ["quit"]}})
    assert Jason.decode!(json) == %{"command" => ["quit"]}
  end

  test "a malformed frame closes the channel" do
    state = connected()
    assert {:stop, :malformed_frame, _state} = Channel.frame_in(state, "not json")
    assert {:stop, :malformed_frame, _state} = Channel.frame_in(state, "[1, 2]")
  end

  test "ping while pongs are fresh; close once a pong is overdue, as a deliberate close and not a crash" do
    state = connected()
    assert {:push, {:ping, ""}, state} = Channel.handle_message(state, {:channel, :ping})

    stale = %{state | last_pong_at: state.last_pong_at - Channel.pong_grace_ms() - 1}
    assert {:stop, {:shutdown, :pong_overdue}, _state} = Channel.handle_message(stale, {:channel, :ping})

    assert {:push, {:ping, ""}, _state} = Channel.handle_message(Channel.pong(stale), {:channel, :ping})
  end

  test "removed tells the device's mpv to stop, tells the session the close is final, and closes" do
    state = connected()
    {:ok, state} = Channel.handle_message(state, {:channel, {:attach, self()}})

    assert {:stop, {:shutdown, :removed}, {1000, "removed"}, [{:text, frame}], %{session: nil}} =
             Channel.removed(state)

    assert Jason.decode!(frame) == %{"command" => ["stop"]}
    assert_received {:transport, {:remote, {:channel_down, {:shutdown, :removed}}}}
  end

  test "closing tells the attached session its channel is down" do
    state = connected()
    assert :ok = Channel.closed(state, :remote)
    refute_received {:transport, _}

    {:ok, state} = Channel.handle_message(state, {:channel, {:attach, self()}})
    assert :ok = Channel.closed(state, :remote)
    assert_received {:transport, {:remote, {:channel_down, :remote}}}
  end

  test "a channel's opening and closing are the player's connection, broadcast and readable" do
    player_id = player_id()
    :ok = MediaCentaur.Playback.subscribe_connections()

    state = connected(player_id)

    assert_received {:player_connection_changed,
                     %Events.PlayerConnectionChanged{player: ^player_id, connected: true}}

    assert player_id in MediaCentaur.Playback.connected_players()

    assert :ok = Channel.closed(state, :remote)

    assert_received {:player_connection_changed,
                     %Events.PlayerConnectionChanged{player: ^player_id, connected: false}}

    refute player_id in MediaCentaur.Playback.connected_players()
  end

  defp assert_eventually(predicate, attempts \\ 50) do
    cond do
      predicate.() -> :ok
      attempts == 0 -> flunk("condition never held")
      true -> Process.sleep(10) && assert_eventually(predicate, attempts - 1)
    end
  end
end
