defmodule MediaCentaurWeb.ViewModel.SeriesDetail do
  @moduledoc """
  Presentation view model for the TV-series detail modal.

  Composes data from two bounded contexts —
  `MediaCentaur.Library` (entity, episodes, watch progress) and
  `MediaCentaur.ReleaseTracking` (announced releases for tracked
  shows) — into a single typed struct the modal LiveView assigns and
  the `DetailPanel` component renders.

  `compose/2` does the cross-context fetch and delegates to `build/4`,
  which is pure and unit-tested without a database.

  Movie collections have their own composer with the same shape
  (`MediaCentaurWeb.ViewModel.CollectionDetail`); leaf kinds (movie /
  video_object) load as plain maps via `Library.ModalEntry`. The detail
  modal's single loader (`MediaCentaurWeb.Live.EntityModal`) resolves
  the container kind once and dispatches between the three.
  """

  alias MediaCentaur.Acquisition
  alias MediaCentaur.Library
  alias MediaCentaur.Library.EpisodeOrder
  alias MediaCentaur.Library.ProgressRecords
  alias MediaCentaur.Library.TitleProgress
  alias MediaCentaur.Library.Views.DetailItem
  alias MediaCentaur.ReleaseTracking
  alias MediaCentaurWeb.ViewModel.EpisodeRow
  alias MediaCentaurWeb.ViewModel.SeasonView

  # `MediaCentaur.ReleaseTracking.Release` is not exported by its
  # owning boundary (per ADR-029 data-decoupling). The composer reads
  # release records by field, not by struct match — same convention as
  # `upcoming_cards.ex`. The shape contract is documented on
  # `build/4`: `[%{air_date, title, season_number, episode_number,
  # released, in_library}]`.

  @enforce_keys [:entity, :seasons]
  defstruct [
    :entity,
    :progress_records,
    :seasons,
    :extras,
    :title_progress,
    # Cached input to `build/4` — kept on the struct so in-memory
    # progress merges can rebuild `seasons` (which carries
    # per-episode state) without a fresh DB query per playback tick.
    :releases,
    # Cached for the same reason: the progress-tick rebuild must not
    # re-query Acquisition either.
    :claimed_units
  ]

  @type t :: %__MODULE__{
          entity: map(),
          progress_records: list(),
          seasons: [SeasonView.t()],
          extras: list(),
          title_progress: TitleProgress.t() | nil,
          releases: [map()],
          claimed_units: MapSet.t({pos_integer(), pos_integer()})
        }

  @doc """
  Loads + composes the view model for a TV series. Returns `:not_found`
  if no `:tv_series` projection row matches `entity_id`. Callers reach
  this through the detail modal's single loader, which resolves the
  container kind via `MediaCentaur.Library.Presentable` first — so
  `compose/2` is only ever asked about ids already known to present as
  `:tv_series`, and its projection read is the data fetch, not a probe.

  Reads the Library half from `MediaCentaur.Library.Views.Detail`
  (Pillar-2 ETS projection, microsecond reads in production; falls
  back to a live build in test mode). Cross-context overlays
  (ReleaseTracking releases) compose at this layer
  per ADR-029, mirroring the HomeLive pattern.

  Reads the profile's records and title progress in one call
  (`Library.ProgressRecords.title_progress/2`), so callers don't have to
  thread them separately.
  """
  @spec compose(Ecto.UUID.t(), Ecto.UUID.t()) :: {:ok, t()} | :not_found
  def compose(profile_id, entity_id) when is_binary(profile_id) and is_binary(entity_id) do
    case Library.Views.detail_by_container(:tv_series, entity_id) do
      %DetailItem{} = detail_item ->
        compose_from_detail(profile_id, detail_item, entity_id)

      nil ->
        :not_found
    end
  end

  defp compose_from_detail(profile_id, detail_item, entity_id) do
    entity =
      Library.PlaybackOverrides.put_on_entity(profile_id, DetailItem.to_entity_view(detail_item))

    %{title_progress: title_progress, records: progress_records} =
      Library.ProgressRecords.title_progress(profile_id, entity)

    entry = %{entity: entity, progress_records: progress_records}

    releases =
      ReleaseTracking.list_relevant_releases_for_library_container(entity_id, :tv_series)

    claimed_units =
      case entity.tmdb_id do
        tmdb_id when is_binary(tmdb_id) -> Acquisition.Plans.claimed_units(tmdb_id)
        _absent -> MapSet.new()
      end

    {:ok, build(entry, releases, title_progress, claimed_units)}
  end

  @doc """
  Pure: builds a `%SeriesDetail{}` from a loaded library entry, the
  releases relevant to it, and the title progress
  (`MediaCentaur.Library.TitleProgress`), whose next item is the row
  flagged `is_resume_target`.

  Releases are expected to be `MediaCentaur.ReleaseTracking.Release.t()`
  rows (or any map with the same fields: `air_date, title,
  season_number, episode_number, released, in_library`).

  No database access. Tests construct the inputs as fixtures.
  """
  @spec build(map(), [map()], TitleProgress.t() | nil, MapSet.t()) :: t()
  def build(entry, releases, title_progress, claimed_units \\ MapSet.new()) do
    seasons = entry.entity.seasons || []
    releases_by_season = Enum.group_by(releases, & &1.season_number)
    library_season_numbers = MapSet.new(seasons, & &1.season_number)
    progress_by_episode_id = index_progress_by_episode_id(entry.progress_records)
    next_id = next_item_id(title_progress)

    library_seasons =
      Enum.map(seasons, fn season ->
        build_library_season(
          season,
          Map.get(releases_by_season, season.season_number, []),
          progress_by_episode_id,
          next_id,
          claimed_units
        )
      end)

    future_seasons =
      releases_by_season
      |> Enum.reject(fn {n, _} -> MapSet.member?(library_season_numbers, n) end)
      |> Enum.sort_by(fn {n, _} -> n end)
      |> Enum.map(fn {n, rels} -> build_future_season(n, rels, claimed_units) end)

    %__MODULE__{
      entity: entry.entity,
      progress_records: entry.progress_records,
      seasons: library_seasons ++ future_seasons,
      extras: entry.entity.extras || [],
      title_progress: title_progress,
      releases: releases,
      claimed_units: claimed_units
    }
  end

  @doc """
  Updates the in-memory view model with new progress data and rebuilds
  the season list. Used by the modal's progress-tick merge path so
  per-episode `state` and `is_resume_target` flags stay current
  without a fresh DB query.

  Pure: reuses the cached `releases` on the
  existing struct.
  """
  @spec with_progress(t(), list(), TitleProgress.t() | nil) :: t()
  def with_progress(%__MODULE__{} = series_detail, progress_records, title_progress) do
    entry = %{entity: series_detail.entity, progress_records: progress_records}

    build(
      entry,
      series_detail.releases || [],
      title_progress,
      series_detail.claimed_units || MapSet.new()
    )
  end

  # --- Library season construction ---

  defp build_library_season(season, season_releases, progress_by_episode_id, next_id, claimed) do
    items =
      build_library_items(
        season,
        season_releases,
        progress_by_episode_id,
        next_id,
        claimed
      )

    total_count = max(length(season.episodes || []), length(season.episode_list || []))

    %SeasonView{
      season_number: season.season_number,
      name: Map.get(season, :name),
      kind: :library,
      items: items,
      extras: Map.get(season, :extras),
      watched_count: count_watched_episodes(items),
      total_count: total_count
    }
  end

  # One row per episode number the season knows about, in order: the
  # episode list TMDB gave us, plus any library or release row numbered
  # outside it (a misparsed `E1080`, an absolute episode number).
  #
  # An episode covered by an earlier episode's item (`EpisodeOrder.items/1`)
  # is part of that item's row and has none of its own.
  #
  # A library row wins over everything — a file is a file. A release row
  # wins over an episode-list entry, because the calendar is refreshed on
  # a cadence where the list is an ingest-time snapshot, and it carries
  # the episode's title.
  #
  # A season whose episode list is empty has never been refreshed
  # (*Refresh episode lists* under Settings → Maintenance); it renders
  # its library and release rows and nothing else, which is what it did
  # before the list existed.
  defp build_library_items(season, releases, progress_by_episode_id, next_id, claimed) do
    episode_map = Map.new(season.episodes || [], &{&1.episode_number, &1})
    release_map = Map.new(releases, &{&1.episode_number, &1})
    listed = Map.new(season.episode_list || [], &{&1.episode_number, &1})
    today = Date.utc_today()
    items = EpisodeOrder.items(%{seasons: [season]})

    later_numbers = Enum.flat_map(items, &later_numbers/1)
    items_by_id = Map.new(items, &{&1.id, &1})

    (Map.keys(listed) ++ Map.keys(episode_map) ++ Map.keys(release_map))
    |> Enum.uniq()
    |> Enum.reject(&(&1 in later_numbers))
    |> Enum.sort()
    |> Enum.map(fn number ->
      cond do
        episode = Map.get(episode_map, number) ->
          cover_range(
            %EpisodeRow.Library{
              episode: episode,
              season_number: season.season_number,
              progress: Map.get(progress_by_episode_id, episode.id),
              is_resume_target: next_id != nil and episode.id == next_id
            },
            items_by_id[episode.id],
            episode_map
          )

        release = Map.get(release_map, number) ->
          build_release_item(release, claimed)

        true ->
          build_listed_item(Map.fetch!(listed, number), season.season_number, today, claimed)
      end
    end)
  end

  defp later_numbers(item),
    do: (item.episode_number + 1)..(item.episode_number + item.episode_count - 1)//1

  # An episode with no file is no item, and stands for itself.
  defp cover_range(row, nil, _episode_map), do: row

  defp cover_range(row, item, episode_map) do
    later = for number <- later_numbers(item), episode = episode_map[number], do: episode
    %{row | episode_count: item.episode_count, later_episodes: later}
  end

  # An episode TMDB lists that no file was imported for. Dated in the
  # future means it has not aired; a past date — or no date at all — is a
  # gap the person can act on, because absence of a date is not evidence
  # that an episode is still to come.
  defp build_listed_item(entry, season_number, today, claimed) do
    fields = [
      season_number: season_number,
      episode_number: entry.episode_number,
      title: entry.name,
      air_date: entry.air_date
    ]

    if entry.air_date && Date.after?(entry.air_date, today),
      do: struct!(EpisodeRow.Upcoming, fields),
      else: struct!(absent_variant(season_number, entry.episode_number, claimed), fields)
  end

  # An aired episode with no file is a gap the person can close, unless
  # something is already closing it — an active pursuit's unit or a live
  # draft plan's. `Plans.claimed_units/1` is that fact.
  defp absent_variant(season_number, episode_number, claimed) do
    if MapSet.member?(claimed, {season_number, episode_number}),
      do: EpisodeRow.InFlight,
      else: EpisodeRow.Missing
  end

  # --- Future season construction ---

  defp build_future_season(season_number, releases, claimed) do
    items =
      releases
      |> Enum.sort_by(& &1.episode_number)
      |> Enum.map(&build_release_item(&1, claimed))

    %SeasonView{
      season_number: season_number,
      name: nil,
      kind: :future,
      items: items,
      extras: [],
      watched_count: nil,
      total_count: length(items)
    }
  end

  # A release row becomes whichever row its air date says it is. The DB
  # query already excludes aired-and-in-library rows, so an aired release
  # here is one the library does not have — the same state an episode-list
  # entry with a past date describes, and therefore the same row. The
  # calendar knows the episode's title, so both carry it.
  defp build_release_item(release, claimed) do
    fields = [
      season_number: release.season_number,
      episode_number: release.episode_number,
      title: release.title,
      air_date: release.air_date
    ]

    if aired?(release),
      do: struct!(absent_variant(release.season_number, release.episode_number, claimed), fields),
      else: struct!(EpisodeRow.Upcoming, fields)
  end

  defp aired?(%{air_date: %Date{} = air_date}), do: Date.compare(air_date, Date.utc_today()) != :gt
  defp aired?(_), do: false

  # --- Helpers (extracted from DetailPanel) ---

  # Episodes, not rows: a watched item counts every episode it covers.
  defp count_watched_episodes(items) do
    Enum.sum(
      for %EpisodeRow.Library{progress: progress, episode_count: count} <- items,
          ProgressRecords.watched?(progress),
          do: count
    )
  end

  defp index_progress_by_episode_id(progress_records) do
    # The records are one profile's: one per playable item (ADR-078),
    # listed under every episode the item covers. The
    # container id (Episode UUID) lives on the synthesised
    # `:playable_item` field that
    # `ProgressRecords.list_for_container/3` attaches at runtime (or that
    # tests inject via `build_progress`).
    progress_records
    |> Enum.map(fn record ->
      {ProgressRecords.progress_container_id(record), record}
    end)
    |> Enum.reject(fn {episode_id, _record} -> is_nil(episode_id) end)
    |> Map.new()
  end

  defp next_item_id(%TitleProgress{next: %{item_id: item_id}}), do: item_id
  defp next_item_id(_title_progress), do: nil
end
