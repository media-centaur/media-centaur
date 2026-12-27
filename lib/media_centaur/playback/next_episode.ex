defmodule MediaCentaur.Playback.NextEpisode do
  @moduledoc """
  Resolves the playable item to queue after the one currently playing (ADR-062).

  `resolve/2` answers "what does the mpv playlist get appended after this
  episode?" for the session's profile — the item on the *literally next*
  episode after the last one the playing item covers
  (`EpisodeOrder.next_item_after/2` never skips a story-order gap),
  carrying the profile's own viewing in flight of it when that counts
  (`ProgressRecords.viewing?/1`, ADR-078). Returns `:none` when the chain ends:
  auto-play is switched off, the episode is the last one, the successor
  isn't downloaded, or its file is missing from disk.

  The `MediaCentaur.Settings.Preferences.AutoPlayNextEpisode` setting is read here, at each
  queueing decision, so flipping it mid-session takes effect at the next
  episode boundary.

  The append command itself is the transport's (`Playback.Transport.queue/3`):
  the resume position rides a **per-entry** `start` option — the global
  `--start` launch flag (ADR-062) applies only to the first file and must
  never leak onto appended entries — and a remote player's entry carries
  the whole session option set, since its instance holds none.
  """

  alias MediaCentaur.Settings.Preferences.AutoPlayNextEpisode
  alias MediaCentaur.Library
  alias MediaCentaur.Library.{EntityShape, EpisodeOrder, TypeResolver}
  alias MediaCentaur.Playback.{Entry, PlayableFks}
  alias MediaCentaur.Library.ProgressRecords

  @doc """
  Returns `{:ok, entry}` for the episode that should follow `episode_id`
  for `profile_id`, or `:none` when nothing should be queued.
  """
  @spec resolve(String.t(), String.t()) :: {:ok, Entry.t()} | :none
  def resolve(profile_id, episode_id) when is_binary(profile_id) and is_binary(episode_id) do
    with true <- AutoPlayNextEpisode.enabled?(),
         {:ok, episode} <- Library.Episodes.fetch(episode_id),
         {:ok, season} <- Library.Seasons.fetch(episode.season_id),
         {:ok, tv_series} <-
           Library.Containers.fetch_with_associations(:tv_series, season.tv_series_id) do
      entity = EntityShape.to_entity_view(tv_series, :tv_series)

      progress_records =
        ProgressRecords.list_for_container(profile_id, :tv_series, season.tv_series_id)

      successor(entity, progress_records, episode_id)
    else
      _ -> :none
    end
  end

  @doc """
  Re-derives episode identity from the path mpv reports playing — the
  ADR-023 recovery discipline, used when a playlist advance lands on a
  file the session didn't queue itself (e.g. an entry queued before a
  backend restart). Returns `:none` when the path isn't an episode of
  the session's entity.
  """
  @spec identify(String.t(), String.t()) :: {:ok, Entry.t()} | :none
  def identify(entity_id, content_url) do
    case TypeResolver.resolve_container(entity_id,
           standalone_movie: false,
           preload: Library.Containers.full_preloads_by_type()
         ) do
      {:ok, type, record} ->
        entity = EntityShape.to_entity_view(record, type)

        leaf_id = PlayableFks.leaf_id_for_path(content_url)

        case PlayableFks.identity(entity, leaf_id) do
          %{episode_id: _episode_id} = identity ->
            {:ok,
             struct!(
               %Entry{entity_id: entity.id, entity_name: entity.name, content_url: content_url},
               identity
             )}

          _ ->
            :none
        end

      :not_found ->
        :none
    end
  end

  defp successor(entity, progress_records, episode_id) do
    with %EpisodeOrder.Item{content_url: content_url} = item <-
           EpisodeOrder.next_item_after(entity, episode_id),
         true <- File.exists?(content_url) do
      {:ok,
       struct!(
         %Entry{
           entity_id: entity.id,
           entity_name: entity.name,
           content_url: content_url,
           start_position: resume_position(progress_records, item.id)
         },
         PlayableFks.item_identity(item)
       )}
    else
      _no_successor -> :none
    end
  end

  # The successor's own viewing in flight, when it counts — the predicate
  # the Play target uses (`MediaCentaur.Library.TitleProgress`).
  defp resume_position(progress_records, episode_id) do
    progress = progress_records |> ProgressRecords.index_progress_by_key() |> Map.get(episode_id)
    if ProgressRecords.viewing?(progress), do: progress.position_seconds / 1, else: 0.0
  end
end
