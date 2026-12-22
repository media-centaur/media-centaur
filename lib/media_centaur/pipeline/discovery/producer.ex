defmodule MediaCentaur.Pipeline.Discovery.Producer do
  @moduledoc """
  GenStage producer for the Discovery pipeline.

  Subscribes to `MediaCentaur.Topics.pipeline_input()` for `{:file_detected}`
  events from the Watcher, converts them to `%Payload{}` structs, and dispatches
  to Broadway processors on demand.

  On startup, sends itself `:recover` to trigger the watcher rescan (ADR-023).

  ## Files wait for TMDB

  Discovery's search needs TMDB, so a detected file is queued only while
  TMDB is available (`IntegrationAvailability.available?(:tmdb)`: a key is
  stored, its last connection test passed, and no request has seen TMDB
  rejecting or failing since). A file detected at any other time is not
  queued and makes no request. It needs no record of its own: the watcher
  wrote its presence row before announcing it, and a presence row with no
  library link is what `Watcher.Rescan.rescan_unlinked/0` announces again.

  That re-announcement runs when TMDB becomes available, on either of the
  two events that can make it so: the TMDB connection test passing
  (`IntegrationHealth`), and TMDB answering again after an outage
  (`IntegrationAvailability`). Each is acted on only if TMDB is available
  once it has arrived. A file already queued when TMDB goes down fails in
  the processor and is announced again the same way.
  """
  use GenStage
  @behaviour Broadway.Acknowledger
  require MediaCentaur.Log, as: Log

  alias MediaCentaur.IntegrationAvailability
  alias MediaCentaur.IntegrationHealth
  alias MediaCentaur.Pipeline.Discovery.InflightSet
  alias MediaCentaur.Pipeline.Payload
  alias MediaCentaur.Pipeline.ProducerQueue

  def start_link(opts), do: GenStage.start_link(__MODULE__, opts)

  @impl true
  def init(_opts) do
    MediaCentaur.Topics.subscribe(MediaCentaur.Topics.pipeline_input())
    IntegrationAvailability.subscribe()
    IntegrationHealth.subscribe()
    send(self(), :recover)
    {:producer, %{queue: :queue.new(), demand: 0, holding?: false}}
  end

  @doc """
  What `:recover` does, given whether watching is on. `Watcher.Supervisor`
  starts its watchers synchronously and sits before the pipeline in the
  application tree, so the answer at this producer's start is final: a
  deliberately disabled watcher (`services:start_watchers` off) is
  skipped, not an error worth logging or retrying.
  """
  @spec recover_action(boolean()) :: :run | :skip
  def recover_action(true), do: :run
  def recover_action(false), do: :skip

  @impl true
  def handle_demand(incoming_demand, state) do
    state = %{state | demand: state.demand + incoming_demand}
    {messages, state} = dispatch(state)
    emit_queue_depth(state.queue)
    {:noreply, messages, state}
  end

  @impl true
  def handle_info({:file_detected, %{path: path, media_dir: media_dir}}, state) do
    cond do
      not IntegrationAvailability.available?(:tmdb) ->
        {:noreply, [], hold(state)}

      InflightSet.claim(path) ->
        payload = build_payload(%{path: path, media_dir: media_dir})
        Log.info(:pipeline, "queued #{Path.basename(path)} — file detected")
        state = %{state | queue: :queue.in(payload, state.queue), holding?: false}
        {messages, state} = dispatch(state)
        emit_queue_depth(state.queue)
        {:noreply, messages, state}

      true ->
        Log.info(:pipeline, "deduped #{Path.basename(path)} — already in flight")
        {:noreply, [], state}
    end
  end

  # The two events that can make TMDB available (moduledoc).
  def handle_info(
        {:integration_health_changed, %IntegrationHealth.Status{id: :tmdb, test_state: :ok}},
        state
      ) do
    announce_waiting_files("the TMDB connection test passed")
    {:noreply, [], state}
  end

  def handle_info({:integration_availability_changed, :tmdb, :up}, state) do
    announce_waiting_files("TMDB is answering again")
    {:noreply, [], state}
  end

  # Startup recovery (ADR-023), in two named operations. The
  # ingestion path spans two contexts and `Pipeline` is the boundary that
  # depends on both, so this is where they compose; neither can call the
  # other (`Watcher` deps `[Library]`, and `Review` is above it).
  #
  # - `Watcher.Rescan.recover/0` — retract what the ignore rules no
  #   longer admit, rescan all media directories to re-detect files
  #   missed while the pipeline was down, and re-emit files the watcher
  #   knows about but the pipeline never finished ingesting (stranded by
  #   a transient TMDB/network failure on a prior run).
  # - `Review.settle_with_library/1` — settle the review queue first,
  #   while nothing is in flight: close items whose file is linked and
  #   re-send approved items whose import did not finish. Review closes
  #   items on link outcomes delivered over PubSub, which has no replay;
  #   this heals a dropped one. The rescan that follows skips an approved
  #   file (Discovery's `settled_reason/1`), so it is imported once.
  def handle_info(:recover, state) do
    case recover_action(MediaCentaur.Watcher.Supervisor.running?()) do
      :run ->
        Log.info(:pipeline, "triggered watcher rescan — startup recovery")

        Task.Supervisor.start_child(MediaCentaur.TaskSupervisor, fn ->
          MediaCentaur.Review.settle_with_library()
          MediaCentaur.Watcher.Rescan.recover()
        end)

      :skip ->
        :ok
    end

    {:noreply, [], state}
  end

  def handle_info(_msg, state) do
    {:noreply, [], state}
  end

  @impl Broadway.Acknowledger
  def ack(:ack_id, successful, failed) do
    Enum.each(successful ++ failed, fn %Broadway.Message{data: %Payload{file_path: path}} ->
      InflightSet.release(path)
    end)

    :ok
  end

  @doc """
  Builds a `%Payload{}` from a file-detected event.

  Exposed as a public function for testing.
  """
  @spec build_payload(map()) :: Payload.t()
  def build_payload(%{path: path, media_dir: media_dir}) do
    %Payload{
      file_path: path,
      media_directory: media_dir
    }
  end

  # One line for a run of waiting files, not one a file: a fresh install
  # can detect a whole library before a key exists.
  defp hold(%{holding?: true} = state), do: state

  defp hold(state) do
    Log.info(:pipeline, "new files wait — TMDB is not available; they are searched when it is")
    %{state | holding?: true}
  end

  defp announce_waiting_files(cause) do
    if IntegrationAvailability.available?(:tmdb) do
      Log.info(:pipeline, "announcing waiting files — #{cause}")

      Task.Supervisor.start_child(
        MediaCentaur.TaskSupervisor,
        &MediaCentaur.Watcher.Rescan.rescan_unlinked/0
      )
    end

    :ok
  end

  defp dispatch(%{demand: 0} = state), do: {[], state}

  defp dispatch(state) do
    {payloads, queue, remaining_demand} = ProducerQueue.dequeue(state.queue, state.demand)
    messages = ProducerQueue.to_messages(payloads, __MODULE__)
    {messages, %{state | queue: queue, demand: remaining_demand}}
  end

  defp emit_queue_depth(queue) do
    :telemetry.execute(
      [:media_centaur, :pipeline, :queue_depth],
      %{depth: :queue.len(queue)},
      %{pipeline: :discovery}
    )
  end
end
