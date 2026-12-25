defmodule MediaCentaurWeb.LibraryHelpers do
  @moduledoc """
  Pure helpers for manipulating the LibraryLive grid — filtering,
  sorting, tab counts, and the reload strategy used after a batch of
  entity changes.

  Operates on lists of `MediaCentaur.Library.Views.BrowseItem` structs
  produced by the Browse projection (Library Schema v2 Phase 3.1).
  When each title was last played is supplied separately via the
  LibraryLive `last_played_by_id` assign (a map of `entity_id =>
  DateTime`, `Library.ProgressRecords.last_played_at_by_title/2`); the
  helper that orders by it receives that map as an explicit argument.

  Display formatting lives in `LibraryFormatters` and the merge of a
  changed progress record in `LibraryProgress`. Per-entry availability arrives on each
  `BrowseItem` (`available?`); this module only phrases the page-level
  offline banner from the per-directory status.
  """

  alias MediaCentaur.Library.TitleProgress
  alias MediaCentaur.Library.Views.BrowseItem

  @movie_kinds [:movie, :movie_series, :video_object]

  # --- Offline banner ---

  @doc """
  The one-line summary shown in `LibraryCards.storage_offline_banner/1`.

  Takes the per-directory state map (`Library.MediaFileAvailability.dir_status/0`)
  and the count of entries currently unavailable. `nil` when no directory
  is offline.
  """
  @spec offline_summary(%{String.t() => atom()}, non_neg_integer()) :: String.t() | nil
  def offline_summary(dir_status, unavailable_count) do
    offline_dirs =
      dir_status
      |> Enum.filter(fn {_dir, state} -> state == :unavailable end)
      |> Enum.map(fn {dir, _} -> dir end)

    case offline_dirs do
      [] ->
        nil

      [dir] ->
        "#{dir} is offline — #{items_phrase(unavailable_count)} temporarily unavailable."

      dirs ->
        "#{length(dirs)} storage locations offline — #{items_phrase(unavailable_count)} temporarily unavailable."
    end
  end

  defp items_phrase(1), do: "1 item"
  defp items_phrase(n), do: "#{n} items"

  # --- Filtering ---

  @spec filtered_by_tab([BrowseItem.t()], :all | :movies | :tv) :: [BrowseItem.t()]
  def filtered_by_tab(entries, :all), do: entries

  def filtered_by_tab(entries, :movies) do
    Enum.filter(entries, &(&1.kind in @movie_kinds))
  end

  def filtered_by_tab(entries, :tv) do
    Enum.filter(entries, &(&1.kind == :tv_series))
  end

  @spec filtered_by_text([BrowseItem.t()], String.t()) :: [BrowseItem.t()]
  def filtered_by_text(entries, ""), do: entries

  def filtered_by_text(entries, text) do
    needle = String.downcase(text)
    Enum.filter(entries, &name_matches?(&1.name, needle))
  end

  defp name_matches?(nil, _needle), do: false
  defp name_matches?(name, needle), do: String.contains?(String.downcase(name), needle)

  # --- Empty-state classification ---

  @doc """
  Why the library has no titles, for Home and the Library grid (UIDR-034).
  The reasons take different actions, so a page diagnoses before it
  renders, and never asserts a cause it has not computed.

    * `:no_media_dirs` — nothing to scan; the fix is in Settings.
    * `:tmdb_not_ready` — directories are set, but no TMDB key is stored
      with a passing test, so the files in them wait
      (`Pipeline.Discovery.Producer`); the fix is in Settings.
    * `:importing` — files are in flight; the fix is to wait.
    * `:nothing_imported` — directories are set and idle but produced
      nothing; the fix is a scan.
  """
  @spec empty_library_reason(%{
          :media_dirs_configured? => boolean(),
          :tmdb_ready? => boolean(),
          :pipeline_queue_depth => non_neg_integer()
        }) :: :no_media_dirs | :tmdb_not_ready | :importing | :nothing_imported
  def empty_library_reason(%{media_dirs_configured?: false}), do: :no_media_dirs
  def empty_library_reason(%{tmdb_ready?: false}), do: :tmdb_not_ready
  def empty_library_reason(%{pipeline_queue_depth: depth}) when depth > 0, do: :importing
  def empty_library_reason(_state), do: :nothing_imported

  @doc """
  Classifies which empty state the library grid should present when no
  cards are visible.

    * `:none` — the grid has cards; show no empty state.
    * `:library_empty` — nothing is indexed at all; prompt the user to
      scan (or configure) their media directories.
    * `:no_matches` — the library has entries but the active tab / text
      filters excluded every one; prompt the user to clear the filter
      rather than to scan.

  `grid_count` is the number of cards currently shown (post-filter);
  `total_count` is the whole-library size (`tab_counts/1`'s `:all`).
  """
  @spec empty_grid_reason(non_neg_integer(), non_neg_integer()) ::
          :none | :library_empty | :no_matches
  def empty_grid_reason(grid_count, _total_count) when grid_count > 0, do: :none
  def empty_grid_reason(_grid_count, 0), do: :library_empty
  def empty_grid_reason(_grid_count, _total_count), do: :no_matches

  @doc """
  The copy shown in the `:no_matches` empty state. Names the search term
  when text filtering is active; otherwise falls back to a generic line
  (the exclusion came from the tab filter alone).
  """
  @spec no_matches_label(String.t()) :: String.t()
  def no_matches_label(""), do: "No titles match your current filters."
  def no_matches_label(text), do: "No titles match “#{text}”."

  # --- Progress ---

  @doc """
  The entries' ids grouped by container kind, as
  `Library.ProgressRecords.title_progresses_by_kind/2` takes them: each
  id is read as the one kind the Browse projection already knows.
  """
  @spec ids_by_kind([BrowseItem.t()]) :: %{optional(BrowseItem.kind()) => [String.t()]}
  def ids_by_kind(entries), do: Enum.group_by(entries, & &1.kind, & &1.id)

  @doc """
  The grid's progress map after a progress event for `entity_id`: the
  event's title progress replaces the title's, with no read. An unstarted
  title is absent, as it is from the bulk read, and its card draws no bar.
  """
  @spec put_title_progress(progress_by_id, String.t(), TitleProgress.t()) :: progress_by_id
        when progress_by_id: %{optional(String.t()) => TitleProgress.t()}
  def put_title_progress(progress_by_id, entity_id, %TitleProgress{state: :unstarted}),
    do: Map.delete(progress_by_id, entity_id)

  def put_title_progress(progress_by_id, entity_id, %TitleProgress{} = title_progress),
    do: Map.put(progress_by_id, entity_id, title_progress)

  @doc """
  The grid's last-played map after a progress event for `entity_id`,
  from the record the event says changed. Its time is the title's last
  played when newer than the one held; a record with no time (a hand
  mark) changes nothing. Neither needs a read, so a playback tick costs
  none.

  `:reread` when the event names no record — the end-of-playback refresh,
  or a tick whose row has not been written yet: the event cannot say when
  the title was last played, and the caller reads it
  (`Library.ProgressRecords.last_played_at_by_title/2`).
  """
  @spec last_played_after(%{optional(String.t()) => DateTime.t()}, String.t(), map() | nil) ::
          {:ok, %{optional(String.t()) => DateTime.t()}} | :reread
  def last_played_after(_last_played_by_id, _entity_id, nil), do: :reread

  def last_played_after(last_played_by_id, entity_id, %{last_watched_at: %DateTime{} = played_at}) do
    {:ok,
     Map.update(last_played_by_id, entity_id, played_at, fn held ->
       if DateTime.after?(played_at, held), do: played_at, else: held
     end)}
  end

  def last_played_after(last_played_by_id, _entity_id, _undated_record), do: {:ok, last_played_by_id}

  # --- Sorting ---

  @spec sorted_by([BrowseItem.t()], :alpha | :year | :recent | :watched, map()) ::
          [BrowseItem.t()]
  def sorted_by(entries, sort, last_played_by_id \\ %{})

  def sorted_by(entries, :alpha, _last_played_by_id) do
    Enum.sort_by(entries, fn entry -> String.downcase(entry.name || "") end)
  end

  def sorted_by(entries, :year, _last_played_by_id) do
    # Module-aware sort: Erlang term-order on `%Date{}` is calendar →
    # day → month → year (lexicographic on internal struct fields),
    # which would silently mis-order entries from different months.
    # `{:desc, Date}` forces `Date.compare/2`.
    Enum.sort_by(
      entries,
      fn entry -> entry.date_published || ~D[0001-01-01] end,
      {:desc, Date}
    )
  end

  # The Browse projection already orders by `inserted_at desc`. `:recent`
  # is the implicit display order — return entries as-is rather than
  # re-sorting on a field BrowseItem doesn't carry.
  def sorted_by(entries, :recent, _last_played_by_id), do: entries

  def sorted_by(entries, :watched, last_played_by_id),
    do: sorted_by_last_played(entries, last_played_by_id)

  @epoch ~U[2000-01-01 00:00:00Z]

  @doc """
  Sorts entries by most recently played descending. Entries never
  played sort last. Backs the `:watched` sort order.
  """
  @spec sorted_by_last_played([BrowseItem.t()], %{optional(String.t()) => DateTime.t()}) ::
          [BrowseItem.t()]
  def sorted_by_last_played(entries, last_played_by_id) do
    # Module-aware sort: `%DateTime{}` term-order is not chronological;
    # `{:desc, DateTime}` forces `DateTime.compare/2`.
    Enum.sort_by(entries, &Map.get(last_played_by_id, &1.id, @epoch), {:desc, DateTime})
  end

  # --- Tab counts ---

  @spec tab_counts([BrowseItem.t()]) :: %{
          all: non_neg_integer(),
          movies: non_neg_integer(),
          tv: non_neg_integer()
        }
  def tab_counts(entries) do
    Enum.reduce(entries, %{all: 0, movies: 0, tv: 0}, fn entry, counts ->
      counts = %{counts | all: counts.all + 1}

      cond do
        entry.kind in @movie_kinds ->
          %{counts | movies: counts.movies + 1}

        entry.kind == :tv_series ->
          %{counts | tv: counts.tv + 1}

        true ->
          counts
      end
    end)
  end

  # --- Reload strategy ---

  @doc """
  Decides whether the library grid stream needs a full reset or can be
  updated surgically after a batch of entity changes.

  Additions require a full `reset_stream` because `stream_insert/3`
  without an `:at` option appends, which misplaces new entries under
  any non-trivial sort order. Pure deletions and in-place updates are
  handled surgically by `touch_stream_entries/2` — its `entry == nil`
  branch issues `stream_delete_by_dom_id` for IDs that were removed
  from the entries map.

  This keeps the common case (file removed from disk → one card
  disappears) from tearing down the entire grid's DOM, which is
  user-visible as a flash across every item on screen.
  """
  @spec reload_strategy(%{new_entries: list(), changed_ids: MapSet.t()}) ::
          :reset | {:touch, list()}
  def reload_strategy(%{new_entries: [_ | _]}), do: :reset

  def reload_strategy(%{new_entries: [], changed_ids: changed_ids}),
    do: {:touch, MapSet.to_list(changed_ids)}
end
