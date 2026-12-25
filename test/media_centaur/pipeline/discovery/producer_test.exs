defmodule MediaCentaur.Pipeline.Discovery.ProducerTest do
  @moduledoc """
  Discovery searches TMDB for a file only while TMDB is available
  (`IntegrationAvailability.available?(:tmdb)`), and files that waited are
  announced again when it becomes available: by a passing connection test
  or by recovery from an outage.
  """
  use MediaCentaur.DataCase, async: false

  import MediaCentaur.TaskAwaits, only: [await_supervised_tasks: 0]

  alias MediaCentaur.Capabilities
  alias MediaCentaur.IntegrationAvailability
  alias MediaCentaur.IntegrationHealth.Status
  alias MediaCentaur.Library.FilePresence
  alias MediaCentaur.Pipeline.Discovery.InflightSet
  alias MediaCentaur.Pipeline.Discovery.Producer
  alias MediaCentaur.Settings.Config
  alias MediaCentaur.Topics

  @idle %{queue: :queue.new(), demand: 0, holding?: false}

  defp make_tmdb_available do
    Config.update(:tmdb_api_key, "k")
    Capabilities.save_test_result(:tmdb, :ok)
    :ok
  end

  defp detected(path), do: {:file_detected, %{path: path, media_dir: "/media"}}

  describe "a detected file" do
    test "is queued while TMDB is available" do
      make_tmdb_available()

      {:noreply, [], state} = Producer.handle_info(detected("/media/Sample.Movie.2001.mkv"), @idle)

      assert :queue.len(state.queue) == 1
    end

    test "waits while no tested key is stored: not queued, not held in flight" do
      path = "/media/Sample.Movie.2002.mkv"

      {:noreply, [], state} = Producer.handle_info(detected(path), @idle)

      assert :queue.len(state.queue) == 0
      # A later announcement of the same file is not deduplicated away.
      assert InflightSet.claim(path)
    end

    test "waits while TMDB is down" do
      make_tmdb_available()
      IntegrationAvailability.report(:tmdb, {:down, :unreachable})

      {:noreply, [], state} = Producer.handle_info(detected("/media/Sample.Movie.2003.mkv"), @idle)

      assert :queue.len(state.queue) == 0
    end
  end

  describe "when TMDB becomes available" do
    setup do
      media_dir =
        Path.join(System.tmp_dir!(), "discovery_producer_test_#{System.unique_integer([:positive])}")

      File.mkdir_p!(media_dir)
      on_exit(fn -> File.rm_rf!(media_dir) end)

      path = Path.join(media_dir, "Sample.Movie.2004.mkv")
      File.write!(path, "waiting")
      FilePresence.stamp(path, media_dir)

      Topics.subscribe(Topics.pipeline_input())
      %{path: path}
    end

    test "a passing connection test announces the waiting files again", %{path: path} do
      make_tmdb_available()
      passed = {:integration_health_changed, %Status{id: :tmdb, configured?: true, test_state: :ok}}

      {:noreply, [], _state} = Producer.handle_info(passed, @idle)
      await_supervised_tasks()

      assert_receive {:file_detected, %{path: ^path}}, 500
    end

    test "recovery from an outage announces the waiting files again", %{path: path} do
      make_tmdb_available()

      {:noreply, [], _state} =
        Producer.handle_info({:integration_availability_changed, :tmdb, :up}, @idle)

      await_supervised_tasks()

      assert_receive {:file_detected, %{path: ^path}}, 500
    end

    test "TMDB answering while no tested key is stored announces nothing" do
      {:noreply, [], _state} =
        Producer.handle_info({:integration_availability_changed, :tmdb, :up}, @idle)

      await_supervised_tasks()

      refute_receive {:file_detected, _}, 100
    end

    test "another connection's passing test announces nothing" do
      make_tmdb_available()
      passed = {:integration_health_changed, %Status{id: :prowlarr, configured?: true, test_state: :ok}}

      {:noreply, [], _state} = Producer.handle_info(passed, @idle)
      await_supervised_tasks()

      refute_receive {:file_detected, _}, 100
    end
  end
end
