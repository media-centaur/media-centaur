defmodule MediaCentaur.Playback.MpvSessionTransportTest do
  @moduledoc """
  The observer driven through its transport seam: `FakeTransport` stands
  in for the mpv, so the session's reaction to attach, pause, end of file,
  detach and failure is pinned without a process, a socket or a clock.
  """

  use MediaCentaur.DataCase, async: false

  import MediaCentaur.TestFactory
  import MediaCentaur.Eventually

  alias MediaCentaur.Library
  alias MediaCentaur.Playback
  alias MediaCentaur.Playback.Entry
  alias MediaCentaur.Playback.Events
  alias MediaCentaur.Playback.FakeTransport
  alias MediaCentaur.Playback.SessionRegistry
  alias MediaCentaur.Playback.Sessions
  alias MediaCentaur.Playback.Viewing
  alias MediaCentaur.Profiles

  setup do
    path = Path.join(System.tmp_dir!(), "mc-session-#{System.unique_integer([:positive])}.mkv")
    File.write!(path, "")
    on_exit(fn -> File.rm(path) end)

    movie = create_standalone_movie(%{name: "Sample Movie"})

    params = %{
      profile_id: Profiles.owner().id,
      entry: %Entry{
        entity_id: movie.id,
        entity_name: "Sample Movie",
        movie_id: movie.id,
        content_url: path
      },
      transport: FakeTransport.new(self()),
      reattach_window_ms: 100
    }

    Playback.subscribe()

    # A session this test leaves running would show on the next test's
    # Status page as "1 active"; end every session through the public door.
    on_exit(fn ->
      for {{player, entity_id}, _pid} <- SessionRegistry.list(), do: Sessions.stop(player, entity_id)
    end)

    %{params: params, path: path, entity_id: movie.id}
  end

  defp start!(params) do
    :ok = Sessions.play(params, :host)
    pid = SessionRegistry.lookup({:host, params.entry.entity_id})
    assert is_pid(pid)
    pid
  end

  defp attach!(pid) do
    FakeTransport.emit(pid, {:attached, :fresh})
    assert_receive {:mpv_command, ["observe_property", 1, "time-pos"]}
    assert_receive {:playback_state_changed, %Events.PlaybackStateChanged{state: :playing}}
  end

  test "opens the transport with the session options and the located file", %{params: params, path: path} do
    start!(params)

    assert_receive {:transport_opened, launch}
    assert launch.content_url == "fake://" <> path
    assert launch.start_position == 0.0
    assert {"keep-open", "yes"} in launch.session_options
    assert {"resume-playback", "no"} in launch.session_options
    assert Enum.any?(launch.session_options, &match?({"script-opts-append", _}, &1))
  end

  test "attaching observes the properties and broadcasts playing; pause broadcasts paused",
       %{params: params, entity_id: entity_id} do
    pid = start!(params)
    attach!(pid)
    assert_receive {:mpv_command, ["observe_property", 11, "path"]}

    FakeTransport.emit(
      pid,
      {:message, %{"event" => "property-change", "name" => "pause", "data" => true}}
    )

    assert_receive {:playback_state_changed,
                    %Events.PlaybackStateChanged{state: :paused, entity_id: ^entity_id, player: :host}}

    assert %{state: :paused, player: :host} = Sessions.get(:host, entity_id)
  end

  test "end of the playlist quits mpv and ends the session; the transport is closed for good",
       %{params: params, entity_id: entity_id} do
    pid = start!(params)
    attach!(pid)
    ref = Process.monitor(pid)

    FakeTransport.emit(
      pid,
      {:message, %{"event" => "property-change", "name" => "eof-reached", "data" => true}}
    )

    assert_receive {:mpv_command, ["quit"]}
    assert_receive {:playback_state_changed, %Events.PlaybackStateChanged{state: :stopped}}
    assert_receive {:session_ended, %Events.SessionEnded{entity_id: ^entity_id, player: :host}}

    FakeTransport.emit(pid, {:closed, {:ok, :ended}})
    assert_receive {:DOWN, ^ref, :process, ^pid, :normal}
    assert_receive {:transport_closed, true}
    assert Sessions.get(:host, entity_id) == nil
  end

  # mpv 0.42 reports `eof-reached` at the end of every file, a queued
  # successor or not, and then advances by itself (2026-12-02).
  test "end of a file with a successor queued leaves mpv playing on",
       %{params: params, entity_id: entity_id} do
    pid = start!(params)
    attach!(pid)

    for {name, data} <- [{"playlist-count", 2}, {"playlist-pos", 0}, {"eof-reached", true}] do
      FakeTransport.emit(
        pid,
        {:message, %{"event" => "property-change", "name" => name, "data" => data}}
      )
    end

    refute_receive {:mpv_command, ["quit"]}, 50
    refute_received {:playback_state_changed, %Events.PlaybackStateChanged{state: :stopped}}
    assert %{state: :playing} = Sessions.get(:host, entity_id)
  end

  test "a fresh player starts at the title's remembered picture, Fit by default; one that comes back keeps its own",
       %{params: params, entity_id: entity_id} do
    pid = start!(params)
    FakeTransport.emit(pid, {:attached, :fresh})
    assert_receive {:mpv_command, ["set_property", "user-data/fill-width", false]}
    assert_receive {:mpv_command, ["observe_property", 1, "time-pos"]}

    FakeTransport.emit(pid, {:detached, :channel_lost})
    FakeTransport.emit(pid, {:attached, :reconnected})
    assert_receive {:mpv_command, ["observe_property", 1, "time-pos"]}
    refute_receive {:mpv_command, ["set_property", "user-data/fill-width", _]}, 50

    Sessions.stop(:host, entity_id)

    {:ok, _} =
      Library.PlaybackOverrides.upsert(Profiles.owner().id, :movie, entity_id, %{fill_width: true})

    eventually(fn -> Sessions.get(:host, entity_id) == nil end)

    pid = start!(params)
    FakeTransport.emit(pid, {:attached, :fresh})
    assert_receive {:mpv_command, ["set_property", "user-data/fill-width", true]}
  end

  test "a picture the viewer settles on is remembered for the title", %{
    params: params,
    entity_id: entity_id
  } do
    pid = start!(Map.put(params, :capture_debounce_ms, 10))
    attach!(pid)

    FakeTransport.emit(
      pid,
      {:message, %{"event" => "property-change", "name" => "user-data/fill-width", "data" => true}}
    )

    eventually(fn ->
      match?(%{fill_width: true}, Library.PlaybackOverrides.get(Profiles.owner().id, :movie, entity_id))
    end)
  end

  describe "remembered settings — each saved and defaulted on its own" do
    @tracks [
      %{"id" => 1, "type" => "audio", "lang" => "jpn", "codec" => "aac"},
      %{"id" => 2, "type" => "audio", "lang" => "eng", "codec" => "aac"},
      %{"id" => 1, "type" => "sub", "lang" => "eng", "codec" => "subrip"},
      %{"id" => 2, "type" => "sub", "lang" => "spa", "codec" => "subrip"}
    ]

    defp property(pid, name, data),
      do:
        FakeTransport.emit(
          pid,
          {:message, %{"event" => "property-change", "name" => name, "data" => data}}
        )

    defp remembered(entity_id), do: Library.PlaybackOverrides.get(Profiles.owner().id, :movie, entity_id)

    setup %{entity_id: entity_id} do
      {:ok, _} =
        Library.PlaybackOverrides.upsert(Profiles.owner().id, :movie, entity_id, %{
          audio_lang: "jpn",
          subtitle_lang: "eng"
        })

      :ok
    end

    test "a subtitle switch saves the subtitles and leaves the remembered audio alone",
         %{params: params, entity_id: entity_id} do
      pid = start!(Map.put(params, :capture_debounce_ms, 10))
      attach!(pid)
      property(pid, "track-list", @tracks)
      property(pid, "aid", 1)
      property(pid, "sid", 1)
      property(pid, "sid", 2)

      eventually(fn -> match?(%{subtitle_lang: "spa"}, remembered(entity_id)) end)
      assert remembered(entity_id).audio_lang == "jpn"
    end

    test "Default for the subtitles clears them alone and selects the policy's track",
         %{params: params, entity_id: entity_id} do
      pid = start!(Map.put(params, :capture_debounce_ms, 10))
      attach!(pid)
      property(pid, "track-list", @tracks)
      property(pid, "aid", 1)
      property(pid, "sid", 1)
      assert_receive {:mpv_command, ["set_property", "sid", 1]}

      Playback.command(:host, entity_id, {:default, :subtitles})

      assert_receive {:mpv_command, ["set_property", "sid", _policy_choice]}
      eventually(fn -> remembered(entity_id).subtitle_lang == nil end)
      assert remembered(entity_id).audio_lang == "jpn"
    end
  end

  test "a detached transport that comes back is re-observed; nothing ends", %{params: params} do
    pid = start!(params)
    attach!(pid)

    FakeTransport.emit(pid, {:detached, :channel_lost})
    refute_receive {:playback_state_changed, %Events.PlaybackStateChanged{state: :stopped}}, 50

    FakeTransport.emit(pid, {:attached, :reconnected})
    assert_receive {:mpv_command, ["observe_property", 1, "time-pos"]}
    assert Process.alive?(pid)
  end

  test "a detached transport that stays away past the window ends the session",
       %{params: params, entity_id: entity_id} do
    pid = start!(params)
    attach!(pid)
    ref = Process.monitor(pid)

    FakeTransport.emit(pid, {:detached, :channel_lost})

    assert_receive {:playback_state_changed, %Events.PlaybackStateChanged{state: :stopped}}, 500
    assert_receive {:session_ended, %Events.SessionEnded{entity_id: ^entity_id}}
    assert_receive {:DOWN, ^ref, :process, ^pid, :normal}
  end

  test "a deliberate stop quits the player and ends the session", %{params: params, entity_id: entity_id} do
    pid = start!(params)
    attach!(pid)
    ref = Process.monitor(pid)

    :ok = Sessions.stop(:host, entity_id)

    assert_receive {:mpv_command, ["quit"]}
    assert_receive {:playback_state_changed, %Events.PlaybackStateChanged{state: :stopped}}
    assert_receive {:DOWN, ^ref, :process, ^pid, :normal}
    assert_receive {:transport_closed, false}
  end

  test "a file the transport cannot name to the player fails the viewing before anything loads", %{
    params: params,
    entity_id: entity_id
  } do
    :ok = Sessions.play(%{params | transport: FakeTransport.new(self(), locates?: false)}, :host)

    assert_receive {:playback_failed,
                    %Events.PlaybackFailed{
                      entity_id: ^entity_id,
                      reason: :file_unknown,
                      payload: %{message: message}
                    }}

    assert message =~ "indexed"
    refute_received {:transport_opened, _launch}
    assert_receive {:transport_closed, true}
  end

  test "a transport that fails to start broadcasts the failure and ends", %{
    params: params,
    entity_id: entity_id
  } do
    pid = start!(params)
    ref = Process.monitor(pid)

    FakeTransport.emit(pid, {:closed, {:error, :startup_failure, "mpv exited before playback started"}})

    assert_receive {:playback_failed,
                    %Events.PlaybackFailed{entity_id: ^entity_id, reason: :startup_failure}}

    assert_receive {:DOWN, ^ref, :process, ^pid, :normal}
  end

  describe "a reader's commands" do
    test "are rendered to IPC by the session and sent through its transport", %{
      params: params,
      entity_id: entity_id
    } do
      pid = start!(params)
      attach!(pid)

      assert Playback.command(:host, entity_id, :toggle_pause) == :ok
      assert_receive {:mpv_command, ["cycle", "pause"]}

      assert Playback.command(:host, entity_id, {:seek, -10}) == :ok
      assert_receive {:mpv_command, ["seek", -10, "relative"]}

      assert Playback.command(:host, entity_id, {:select_track, :subtitle, :none}) == :ok
      assert_receive {:mpv_command, ["set_property", "sid", "no"]}

      # No prompt shows, so activating one does nothing.
      assert Playback.command(:host, entity_id, :activate_prompt) == :ok
      refute_receive {:mpv_command, ["playlist-next"]}, 50
      refute_receive {:mpv_command, ["seek", _, "absolute"]}, 50
    end

    test "a seek never crosses the end: it stops short, then there is nothing to send", %{
      params: params,
      entity_id: entity_id
    } do
      pid = start!(params)
      attach!(pid)

      FakeTransport.emit(
        pid,
        {:message, %{"event" => "property-change", "name" => "duration", "data" => 90.0}}
      )

      FakeTransport.emit(
        pid,
        {:message, %{"event" => "property-change", "name" => "time-pos", "data" => 85.0}}
      )

      assert Playback.command(:host, entity_id, {:seek, 30}) == :ok
      assert_receive {:mpv_command, ["seek", 89.0, "absolute+exact"]}

      FakeTransport.emit(
        pid,
        {:message, %{"event" => "property-change", "name" => "time-pos", "data" => 89.5}}
      )

      assert Playback.command(:host, entity_id, {:seek, 30}) == :ok
      refute_receive {:mpv_command, ["seek", _, "relative"]}, 50
    end

    test "a command for a viewing that does not exist is refused", %{entity_id: entity_id} do
      assert Playback.command(:host, entity_id, :toggle_pause) == {:error, :no_session}
    end
  end

  describe "the viewing stream" do
    test "carries the viewing on attach, on every discrete change, and on position once a second; ends with the session",
         %{params: params, entity_id: entity_id} do
      Playback.subscribe_viewing(:host)
      pid = start!(params)
      attach!(pid)
      assert_receive {:viewing, %Viewing{entity_id: ^entity_id, player: :host, state: :playing}}

      FakeTransport.emit(
        pid,
        {:message, %{"event" => "property-change", "name" => "pause", "data" => true}}
      )

      assert_receive {:viewing, %Viewing{state: :paused}}

      FakeTransport.emit(
        pid,
        {:message, %{"event" => "property-change", "name" => "sub-text", "data" => "A line"}}
      )

      assert_receive {:viewing, %Viewing{subtitle_text: "A line"}}

      FakeTransport.emit(pid, {:message, %{"event" => "property-change", "name" => "sub-text"}})
      assert_receive {:viewing, %Viewing{subtitle_text: nil}}

      FakeTransport.emit(
        pid,
        {:message, %{"event" => "property-change", "name" => "chapter", "data" => 1}}
      )

      assert_receive {:viewing, %Viewing{chapter: 1}}

      FakeTransport.emit(
        pid,
        {:message, %{"event" => "property-change", "name" => "time-pos", "data" => 1.0}}
      )

      FakeTransport.emit(
        pid,
        {:message, %{"event" => "property-change", "name" => "time-pos", "data" => 1.5}}
      )

      assert_receive {:viewing, %Viewing{position_seconds: 1.0}}
      refute_receive {:viewing, %Viewing{position_seconds: 1.5}}, 50

      Sessions.stop(:host, entity_id)
      assert_receive {:viewing_ended, %Events.ViewingEnded{entity_id: ^entity_id, player: :host}}
    end
  end

  describe "a player that draws no subtitles" do
    test "never has a bitmap track enforced; a file with only bitmap tracks gets subtitles off",
         %{params: params} do
      params = %{params | transport: FakeTransport.new(self(), draws_subtitles?: false)}
      pid = start!(params)
      attach!(pid)

      tracks = [
        %{"id" => 1, "type" => "audio", "lang" => "eng", "codec" => "dts"},
        %{"id" => 1, "type" => "sub", "lang" => "eng", "codec" => "hdmv_pgs_subtitle"}
      ]

      FakeTransport.emit(
        pid,
        {:message, %{"event" => "property-change", "name" => "track-list", "data" => tracks}}
      )

      assert_receive {:mpv_command, ["set_property", "sid", "no"]}
      refute_receive {:mpv_command, ["set_property", "sid", 1]}, 50
    end
  end
end
