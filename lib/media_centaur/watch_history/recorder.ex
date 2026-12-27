defmodule MediaCentaur.WatchHistory.Recorder do
  @moduledoc """
  GenServer that subscribes to `"library:watch_completed"` and records
  what each completion finished: one `WatchHistory.Event`, or one per
  episode for a file covering an episode range.

  `{:entity_watch_completed, record, actor}` is published once per
  completion — by `Library.ProgressRecords.finish/3` for every playback
  finish (a second finish of an item is a second viewing, and a second
  event), and by `Library.ProgressRecords.mark_completed/2` when Mark
  watched sets a mark that was not set — so no dedup is needed here.
  An event takes the profile from the progress row that completed
  (ADR-078). The actor is not stored — the row records whose viewing it
  is — but rides on `{:watch_events_created, events, actor}`, one message
  per completion with its events in episode order, so the completion is
  shared only when a person finished it (ADR-082).
  """
  use GenServer

  require MediaCentaur.Log, as: Log

  import Ecto.Query

  alias MediaCentaur.{Repo, Topics, WatchHistory}
  alias MediaCentaur.Library.{Episode, EpisodeCoverage, Movie, VideoObject}

  def start_link(opts) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  @impl true
  def init(_opts) do
    Topics.subscribe(Topics.library_watch_completed())
    {:ok, %{}}
  end

  @impl true
  def handle_info({:entity_watch_completed, record, actor}, state) do
    # `record_completion/2` reads the title from the database before
    # inserting. Running them inline blocks the mailbox — a binge restoration
    # that fires several `:entity_watch_completed` events at once would
    # serialize on this single GenServer. Offload to the task supervisor.
    Task.Supervisor.start_child(MediaCentaur.TaskSupervisor, fn ->
      record_completion(record, actor)
    end)

    {:noreply, state}
  end

  def handle_info(_msg, state), do: {:noreply, state}

  # --- Private ---

  defp record_completion(record, actor) do
    record = Repo.preload(record, :playable_item)

    with {:ok, finished} <- finished(record.playable_item),
         {:ok, events} <- finished |> event_attrs(record) |> WatchHistory.create_events() do
      Topics.publish(Topics.watch_history_events(), {:watch_events_created, events, actor})
      Log.info(:playback, "watch history: recorded — #{Enum.map_join(events, ", ", & &1.title)}")
    else
      {:error, reason} ->
        Log.error(:playback, "watch history: could not record — #{inspect(reason)}")
    end
  end

  # The events of one completion share its time and the file's length.
  defp event_attrs(finished, record) do
    completed_at = DateTime.utc_now(:second)
    share = record.duration_seconds / length(finished)

    for attrs <- finished do
      Map.merge(attrs, %{
        profile_id: record.profile_id,
        duration_seconds: share,
        completed_at: completed_at
      })
    end
  end

  # What finishing the item finished: the movie, the extra, or every
  # episode the item covers, in episode order.
  defp finished(%{container_type: :movie, container_id: id}) do
    case Repo.get(Movie, id) do
      nil -> {:error, :movie_not_found}
      movie -> {:ok, [%{entity_type: :movie, movie_id: id, title: movie.name}]}
    end
  end

  defp finished(%{container_type: :video_object, container_id: id}) do
    case Repo.get(VideoObject, id) do
      nil -> {:error, :video_object_not_found}
      video -> {:ok, [%{entity_type: :video_object, video_object_id: id, title: video.name}]}
    end
  end

  defp finished(%{container_type: :episode, id: playable_item_id}) do
    query =
      from coverage in EpisodeCoverage,
        join: e in Episode,
        on: e.id == coverage.episode_id,
        join: s in assoc(e, :season),
        join: tv in assoc(s, :tv_series),
        where: coverage.playable_item_id == ^playable_item_id,
        order_by: e.episode_number,
        select: %{
          episode_id: e.id,
          episode_name: e.name,
          episode_number: e.episode_number,
          season_number: s.season_number,
          series_name: tv.name
        }

    case Repo.all(query) do
      [] ->
        {:error, :episode_not_found}

      episodes ->
        {:ok,
         for episode <- episodes do
           %{entity_type: :episode, episode_id: episode.episode_id, title: format_episode_title(episode)}
         end}
    end
  end

  defp finished(nil), do: {:error, :playable_item_missing}

  defp format_episode_title(%{
         series_name: series,
         season_number: season_number,
         episode_number: episode_number,
         episode_name: episode_name
       }) do
    season_num = String.pad_leading("#{season_number}", 2, "0")
    ep_num = String.pad_leading("#{episode_number}", 2, "0")
    code = "S#{season_num}E#{ep_num}"

    if episode_name && episode_name != "" do
      "#{series} #{code} — #{episode_name}"
    else
      "#{series} #{code}"
    end
  end
end
