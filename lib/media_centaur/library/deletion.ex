defmodule MediaCentaur.Library.Deletion do
  @moduledoc """
  Removes files from the library.

  Two shapes of caller share one cleanup cascade:

    * **User-initiated** — `delete_file/1`, `delete_files/1` and
      `delete_folder/2` remove the files from disk first, then clean
      the records and broadcast `entities_changed` once per call.
    * **Already gone** — `cleanup_removed_files/1` cleans records for
      paths that disappeared on their own (inotify deletions via
      `Library.FileEventHandler`, TTL expiry via `Library.AbsenceSweeper`).

  The cascade groups removed files by top-level entity and walks upward
  from the file rows: it deletes the `WatchedFile` rows, then each
  playable item left with no file, then each episode left with no
  playable item, and destroys the entity outright when no `WatchedFile`
  remains. A file is one of possibly several of its playable item, so
  removing it never removes the item, the episode or the progress while
  another file remains.
  """
  require MediaCentaur.Log, as: Log
  import Ecto.Query

  alias MediaCentaur.Repo
  alias MediaCentaur.Library
  alias MediaCentaur.Library.{EntityCascade, FilePresence, PlayableItem, WatchedFile}
  alias MediaCentaur.Library.Helpers

  import EntityCascade,
    only: [bulk_destroy: 2, delete_images: 1]

  # ---------------------------------------------------------------------------
  # Disk deletion — user-initiated, from the detail modal and Review
  # ---------------------------------------------------------------------------

  @doc """
  Deletes a single file from disk and cleans up its library records.

  `:enoent` (file already gone) is treated as success — the library cleanup
  still runs to remove DB records.
  """
  @spec delete_file(String.t()) :: {:ok, [String.t()]} | {:error, atom()}
  def delete_file(file_path), do: delete_files([file_path])

  @doc """
  Deletes a batch of files from disk and cleans up their library records
  in **one** pass — a single cleanup cascade and a single
  `entities_changed` broadcast for the whole batch, instead of paying the
  per-file cascade N times (the cost that made multi-file deletes hold
  the UI's "Deleting…" state for seconds).

  Per-file `:enoent` is treated as success — the records still need
  cleaning. Any other rm failure leaves that file out of the cleanup and
  fails the batch with the first failure's reason, **after** the rest of
  the batch has been deleted and cleaned.
  """
  @spec delete_files([String.t()]) :: {:ok, [String.t()]} | {:error, atom()}
  def delete_files(file_paths) do
    {removed_paths, failures} =
      Enum.reduce(file_paths, {[], []}, fn file_path, {removed, failed} ->
        case File.rm(file_path) do
          :ok ->
            Log.info(:library, "deleted file — #{file_path}")
            {[file_path | removed], failed}

          {:error, :enoent} ->
            Log.info(:library, "cleaned up records — file already absent: #{file_path}")
            {[file_path | removed], failed}

          {:error, reason} ->
            Log.warning(:library, "failed to delete file — #{file_path}: #{reason}")
            {removed, [reason | failed]}
        end
      end)

    {:ok, entity_ids} = cleanup_and_broadcast(Enum.reverse(removed_paths))

    case Enum.reverse(failures) do
      [] -> {:ok, entity_ids}
      [first_reason | _rest] -> {:error, first_reason}
    end
  end

  @doc """
  Deletes a folder and all its contents from disk, then cleans up library
  records for all WatchedFiles that were under that folder.

  `file_paths` must be collected *before* deletion because `rm -rf` does not
  generate per-file inotify events.
  """
  @spec delete_folder(String.t(), [String.t()]) :: {:ok, [String.t()]} | {:error, any()}
  def delete_folder(folder_path, file_paths) do
    media_dirs = MediaCentaur.Settings.Config.get(:media_dirs) || []

    if folder_path in media_dirs do
      Log.warning(:library, "refused to delete media directory — #{folder_path}")
      {:error, :media_directory}
    else
      delete_folder_unsafe(folder_path, file_paths)
    end
  end

  # ---------------------------------------------------------------------------
  # Record cleanup — shared by the paths above and by file-removal events
  # ---------------------------------------------------------------------------

  @doc """
  Immediately cleans up all library records associated with the given file paths.
  Returns a list of affected entity IDs (for broadcasting).

  Also drops the `Library.FilePresence` row for each path — a file gone from
  disk has nothing left for `Watcher.Rescan.rescan_unlinked/0` to recover,
  and leaving the row behind let a later startup recovery pass resurrect a
  deleted title from a path that no longer exists (the incident this guards
  against). `AbsenceSweeper.purge_expired/1` also calls this before its own
  `FilePresence.delete_paths/1` — redundant with the call here, but harmless
  (deleting an already-gone row is a no-op).
  """
  @spec cleanup_removed_files([String.t()]) :: [String.t()]
  def cleanup_removed_files([]), do: []

  def cleanup_removed_files(file_paths) do
    watched_files = Library.Files.list_by_paths(file_paths)

    entity_ids =
      if watched_files == [] do
        []
      else
        do_cleanup(watched_files, file_paths)
      end

    FilePresence.delete_paths(file_paths)

    entity_ids
  end

  @doc """
  Removes what a moved file left behind. Episode mapping re-points a
  file from one episode to another (`EpisodeMapping.confirm/2`); each of
  the given playable items that now has no file goes, with an episode it
  leaves with no playable item and a season that leaves with no episode.
  An item that still has a file is untouched.

  The same upward walk `cleanup_removed_files/1` runs when a file is
  removed. Call it after the whole batch of moves: a shifted release
  passes each episode from one file to the next, and an episode emptied
  halfway through is filled again by the next move.
  """
  @spec prune_emptied_episodes([Ecto.UUID.t()]) :: :ok
  def prune_emptied_episodes([]), do: :ok

  def prune_emptied_episodes(playable_item_ids) do
    episodes = delete_emptied_episodes(Enum.uniq(playable_item_ids))
    season_ids = episodes |> Enum.map(& &1.season_id) |> Enum.uniq()
    seasons = Repo.all(from(s in Library.Season, where: s.id in ^season_ids))

    cleanup_empty_seasons(seasons)
    seasons |> Enum.map(& &1.tv_series_id) |> Enum.uniq() |> Helpers.broadcast_entities_changed()
    :ok
  end

  # ---------------------------------------------------------------------------
  # Cleanup cascade
  # ---------------------------------------------------------------------------

  defp do_cleanup(watched_files, file_paths) do
    file_path_set = MapSet.new(file_paths)

    watched_files
    |> Enum.group_by(&Library.Files.top_level_entity_id/1)
    |> Enum.reject(fn {entity_id, _files} -> is_nil(entity_id) end)
    |> Enum.flat_map(fn {entity_id, files} ->
      cleanup_entity_files(entity_id, files, file_path_set)
    end)
    |> Enum.uniq()
  end

  defp cleanup_entity_files(entity_id, watched_files, removed_paths) do
    files_to_delete = Enum.filter(watched_files, &MapSet.member?(removed_paths, &1.file_path))
    seasons = Library.Seasons.list_for_tv_series(entity_id)

    delete_extras_for_paths(entity_id, removed_paths)

    if files_to_delete != [] do
      ids = Enum.map(files_to_delete, & &1.id)
      # `ids` is derived from `removed_paths`, which arrives via the
      # {:files_removed, paths} broadcast. The two emitters of that
      # broadcast — `Library.AbsenceSweeper.purge_expired/1` and the
      # watcher's inotify deletion flush — are themselves availability-
      # safe (the policy filters on `:media_dir in ^available_dirs`,
      # and inotify only fires for files whose drive is mounted by
      # definition). So the destructive op here inherits the upstream
      # filter and doesn't need its own.
      # credo:disable-for-next-line MediaCentaur.Credo.Checks.DestructiveFileQuery
      Repo.delete_all(from(w in WatchedFile, where: w.id in ^ids))
    end

    files_to_delete
    |> Enum.map(& &1.playable_item_id)
    |> Enum.uniq()
    |> delete_emptied_episodes()

    # Check if entity is now orphaned (no remaining WatchedFiles)
    remaining_files = Library.Files.list_by_entity_id(entity_id)

    if remaining_files == [] do
      delete_entity_cascade(entity_id)
    else
      cleanup_empty_seasons(seasons)
    end

    [entity_id]
  end

  # The walk upward from the removed file rows: a playable item left with
  # no file goes, and every episode it covered that no item covers any
  # longer goes with it. An item that still has a file keeps its
  # episodes and its progress.
  #
  # Only episodes need this step. A movie or video object is the entity
  # the files were grouped under (a collection's movie included), so the
  # orphan check in `cleanup_entity_files/3` removes it.
  defp delete_emptied_episodes(playable_item_ids) do
    emptied =
      Repo.all(
        from(p in PlayableItem,
          left_join: w in WatchedFile,
          on: w.playable_item_id == p.id,
          where: p.id in ^playable_item_ids and p.container_type == :episode and is_nil(w.id)
        )
      )

    emptied_ids = Enum.map(emptied, & &1.id)
    episode_ids = Library.PlayableItems.covered_episode_ids(emptied_ids)

    Repo.delete_all(from(p in PlayableItem, where: p.id in ^emptied_ids))

    episodes =
      Repo.all(
        from(e in Library.Episode,
          left_join: coverage in Library.EpisodeCoverage,
          on: coverage.episode_id == e.id,
          where: e.id in ^episode_ids and is_nil(coverage.playable_item_id),
          preload: [:images]
        )
      )

    Enum.each(episodes, &delete_images(&1.images))
    bulk_destroy(episodes, Library.Episode)
    episodes
  end

  defp delete_extras_for_paths(entity_id, removed_paths) do
    matched_extras =
      Enum.filter(
        Library.Extras.list_for_owner(entity_id),
        &(&1.content_url && MapSet.member?(removed_paths, &1.content_url))
      )

    bulk_destroy(matched_extras, Library.Extra)
  end

  defp cleanup_empty_seasons(seasons) do
    Enum.each(seasons, fn season ->
      if Library.Episodes.list_for_season(season.id) == [] do
        bulk_destroy(Library.Extras.list_for_season(season.id), Library.Extra)
        Library.Seasons.destroy!(season)
      end
    end)
  end

  defp delete_entity_cascade(entity_id) do
    if Library.Files.list_by_entity_id(entity_id) == [] do
      EntityCascade.destroy!(entity_id)
    else
      Log.info(
        :library,
        "skipped cascade — entity #{MediaCentaur.Format.short_id(entity_id)} gained files during cleanup"
      )

      :ok
    end
  end

  # ---------------------------------------------------------------------------
  # Internal
  # ---------------------------------------------------------------------------

  defp delete_folder_unsafe(folder_path, file_paths) do
    case File.rm_rf(folder_path) do
      {:ok, _removed} ->
        Log.info(:library, "deleted folder — #{folder_path}")
        cleanup_and_broadcast(file_paths)

      {:error, reason, _failed_path} ->
        Log.warning(:library, "failed to delete folder — #{folder_path}: #{reason}")
        {:error, reason}
    end
  end

  defp cleanup_and_broadcast(file_paths) do
    entity_ids = cleanup_removed_files(file_paths)
    Helpers.broadcast_entities_changed(entity_ids)
    {:ok, entity_ids}
  end
end
