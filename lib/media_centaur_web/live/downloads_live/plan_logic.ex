defmodule MediaCentaurWeb.DownloadsLive.PlanLogic do
  @moduledoc """
  Pure selection logic for the targeting picker (UIDR-014, ADR-030):
  the chosen-units set, season tri-states, and the quick-action
  presets. The LiveView holds a `MapSet` of `{season, episode}` tuples;
  every function here maps `(selection, chosen)` to a new `chosen` or a
  derived display fact. Checkbox state is the single source of truth —
  presets only write into it.

  Only **pickable** units participate: aired and not already in the
  library (in-library rows render greyed; unaired rows render inert —
  subtractions shown, never silently applied).
  """

  alias MediaCentaur.Acquisition.PlanEvents
  alias MediaCentaur.Acquisition.Plans.DownloadScope
  alias MediaCentaur.Acquisition.Targeting
  alias MediaCentaur.Acquisition.ViewModels.{GapEvidence, GapVerdict, PlanBoard, Rejection}
  alias MediaCentaur.Search.SearchTerms
  alias MediaCentaur.Settings.Preferences.PlanningMode
  alias MediaCentaur.TMDB.Title
  alias MediaCentaur.Watchlist.TitleIntent
  alias MediaCentaurWeb.Components.Detail.TitlePreview

  @type unit :: {pos_integer(), pos_integer()}

  @doc "All pickable `{season, episode}` units of a selection."
  @spec pickable_units(Targeting.Selection.t()) :: [unit()]
  def pickable_units(%Targeting.Selection{seasons: seasons}) do
    for season <- seasons,
        episode <- season.episodes,
        episode.aired? and not episode.in_library?,
        do: {episode.season_number, episode.episode_number}
  end

  @doc "The pickable units of one season."
  @spec pickable_units(Targeting.Selection.t(), pos_integer()) :: [unit()]
  def pickable_units(%Targeting.Selection{} = selection, season_number) do
    selection
    |> pickable_units()
    |> Enum.filter(fn {season, _episode} -> season == season_number end)
  end

  @doc "Toggles one unit in the chosen set (no-op for unpickable units)."
  @spec toggle_unit(MapSet.t(), Targeting.Selection.t(), unit()) :: MapSet.t()
  def toggle_unit(chosen, %Targeting.Selection{} = selection, unit) do
    cond do
      unit not in pickable_units(selection) -> chosen
      MapSet.member?(chosen, unit) -> MapSet.delete(chosen, unit)
      true -> MapSet.put(chosen, unit)
    end
  end

  @doc """
  Toggles a whole season: any pickable unit unchosen → choose them all;
  all chosen → clear the season.
  """
  @spec toggle_season(MapSet.t(), Targeting.Selection.t(), pos_integer()) :: MapSet.t()
  def toggle_season(chosen, %Targeting.Selection{} = selection, season_number) do
    season_units = pickable_units(selection, season_number)

    if Enum.all?(season_units, &MapSet.member?(chosen, &1)) do
      Enum.reduce(season_units, chosen, &MapSet.delete(&2, &1))
    else
      Enum.reduce(season_units, chosen, &MapSet.put(&2, &1))
    end
  end

  @doc """
  The season checkbox's display state: `:checked` (every pickable unit
  chosen, and there are some), `:indeterminate` (some chosen, or all
  chosen but unpickable rows exist in the season — the subtraction
  stays visible), `:unchecked`, or `:disabled` (nothing pickable).
  """
  @spec season_state(MapSet.t(), Targeting.Selection.t(), Targeting.Season.t()) ::
          :checked | :indeterminate | :unchecked | :disabled
  def season_state(chosen, %Targeting.Selection{} = selection, %Targeting.Season{} = season) do
    season_units = pickable_units(selection, season.season_number)
    chosen_count = Enum.count(season_units, &MapSet.member?(chosen, &1))
    unpickable? = length(season.episodes) > length(season_units)

    cond do
      season_units == [] -> :disabled
      chosen_count == 0 -> :unchecked
      chosen_count < length(season_units) -> :indeterminate
      unpickable? -> :indeterminate
      true -> :checked
    end
  end

  @doc """
  Quick-action presets writing into the chosen set:

  * `:everything_aired` — the design default: the `:everything`
    download scope (`DownloadScope.units/2`), every pickable unit minus
    tracked wants — release tracking is already on those (ADR-056).
  * `:continue` — default units strictly after the library's last
    present episode (everything when the library has none).
  * `:latest_season` — the `:latest_season` download scope: the
    pickable units of the latest season that has aired, nothing when
    that season is had.
  * `:clear` — the empty set (the picker's "Clear selected"), the
    escape from the everything-aired default the picker opens with.

  Presets skip tracked units; the units themselves stay pickable —
  checking one is the user's explicit override.
  """
  @spec apply_preset(
          Targeting.Selection.t(),
          :everything_aired | :continue | :latest_season | :clear
        ) :: MapSet.t()
  def apply_preset(%Targeting.Selection{} = selection, :everything_aired) do
    selection |> DownloadScope.units(:everything) |> MapSet.new()
  end

  def apply_preset(%Targeting.Selection{} = selection, :continue) do
    last_owned =
      for season <- selection.seasons,
          episode <- season.episodes,
          episode.in_library?,
          reduce: nil do
        acc -> max_unit(acc, {episode.season_number, episode.episode_number})
      end

    selection
    |> Targeting.default_units()
    |> Enum.filter(fn unit -> last_owned == nil or unit > last_owned end)
    |> MapSet.new()
  end

  def apply_preset(%Targeting.Selection{} = selection, :latest_season) do
    selection |> DownloadScope.units(:latest_season) |> MapSet.new()
  end

  def apply_preset(%Targeting.Selection{}, :clear), do: MapSet.new()

  @doc """
  The mode the picker's Download split performs from its main segment —
  the one resolved into the plan param identity when the picker opened
  (the link's, else the person's default). Nil off the picker: the
  board's param is a plan id and the modal is closed on nil.
  """
  @spec picker_mode(term()) :: PlanningMode.mode() | nil
  def picker_mode({_tmdb_id, _tmdb_type, mode}), do: mode
  def picker_mode(_param), do: nil

  defp max_unit(nil, unit), do: unit
  defp max_unit(acc, unit) when unit > acc, do: unit
  defp max_unit(acc, _unit), do: acc

  @doc "Chosen units in airing order — the shape `Plans.create_series_plan/3` takes."
  @spec chosen_in_order(MapSet.t(), Targeting.Selection.t()) :: [unit()]
  def chosen_in_order(chosen, %Targeting.Selection{} = selection) do
    selection
    |> pickable_units()
    |> Enum.filter(&MapSet.member?(chosen, &1))
  end

  @doc """
  The plan modal's shell backdrop — one cinematic identity following the
  request through every stage (UIDR-014). Sources, in the order each
  stage trusts them:

  * `:loading` — the picked search result (`identity`), so the modal
    opens already dressed instead of as a gray box.
  * `:targeting` — the series' own backdrop, identity as the fallback.
  * `:movie_confirm` — the detail-shaped preview (backdrop, then poster).
  * `:board` — release tracking's local cache (`artwork`), then whatever
    the earlier stages of this session already showed. A refresh loses
    the in-session fallbacks; the async `TmdbArtwork.ensure/2` fills the cache
    so the next open wears it again.
  * `:error` — nothing. An honest dead end isn't a cinematic moment.

  `sources` carries `%{identity:, selection:, movie:, artwork:}`, any of
  them nil.
  """
  @spec shell_backdrop_url(atom(), map()) :: String.t() | nil
  def shell_backdrop_url(:loading, sources), do: identity_backdrop(sources.identity)

  def shell_backdrop_url(:targeting, sources) do
    selection_backdrop(sources.selection) || identity_backdrop(sources.identity)
  end

  def shell_backdrop_url(:movie_confirm, sources), do: movie_backdrop(sources.movie)

  def shell_backdrop_url(:board, sources) do
    artwork_backdrop(sources.artwork) || movie_backdrop(sources.movie) ||
      selection_backdrop(sources.selection) || identity_backdrop(sources.identity)
  end

  def shell_backdrop_url(_loading_or_error, _sources), do: nil

  @doc "Hotlinked TMDB backdrop at modal width — nil path stays nil."
  @spec tmdb_backdrop_url(String.t() | nil) :: String.t() | nil
  def tmdb_backdrop_url(nil), do: nil
  def tmdb_backdrop_url(path), do: MediaCentaurWeb.LiveHelpers.tmdb_cdn_url(path, :w1280)

  @doc "Hotlinked TMDB logo at lockup width — nil path stays nil."
  @spec tmdb_logo_url(String.t() | nil) :: String.t() | nil
  def tmdb_logo_url(nil), do: nil
  def tmdb_logo_url(path), do: MediaCentaurWeb.LiveHelpers.tmdb_cdn_url(path, :w500)

  @doc """
  The pinned identity lockup per stage — what `CinematicShell`'s
  orientation block introduces the title with: logo (hotlinked) when
  TMDB has one, title as logotype fallback, tagline when the stage
  knows it. `nil` when the stage has nothing to introduce (error, or
  loading before a picked identity arrives).

  Mirrors `shell_backdrop_url/2`'s source-per-stage chain so the
  lockup and the backdrop always describe the same title. `sources`
  carries `%{identity:, selection:, movie:, board:}`, any of them nil.
  """
  @spec lockup(atom(), map()) ::
          %{title: String.t() | nil, logo_url: String.t() | nil, tagline: String.t() | nil} | nil
  def lockup(:loading, %{identity: %Title{} = identity}),
    do: %{title: identity.name, logo_url: nil, tagline: nil}

  def lockup(:targeting, %{selection: %Targeting.Selection{} = selection}),
    do: %{title: selection.title, logo_url: tmdb_logo_url(selection.logo_path), tagline: nil}

  def lockup(:targeting, %{identity: %Title{} = identity}),
    do: %{title: identity.name, logo_url: nil, tagline: nil}

  def lockup(:movie_confirm, %{movie: %TitlePreview{} = movie}),
    do: %{title: movie.title, logo_url: movie.logo_url, tagline: movie.tagline}

  def lockup(:board, %{board: %PlanBoard{} = board} = sources),
    do: %{title: board.title, logo_url: carried_logo(sources), tagline: nil}

  def lockup(_stage, _sources), do: nil

  # The board struct carries no artwork; the logo rides over from
  # whichever earlier stage of this session knew it.
  defp carried_logo(sources) do
    case sources do
      %{movie: %TitlePreview{logo_url: url}} when is_binary(url) -> url
      %{selection: %Targeting.Selection{logo_path: path}} when is_binary(path) -> tmdb_logo_url(path)
      _ -> nil
    end
  end

  defp identity_backdrop(%Title{backdrop_path: path}), do: tmdb_backdrop_url(path)
  defp identity_backdrop(_absent), do: nil

  defp selection_backdrop(%Targeting.Selection{backdrop_path: path}), do: tmdb_backdrop_url(path)
  defp selection_backdrop(_absent), do: nil

  defp movie_backdrop(%TitlePreview{} = movie), do: movie.backdrop_url || movie.poster_url
  defp movie_backdrop(_absent), do: nil

  defp artwork_backdrop(%{backdrop_url: url}) when is_binary(url), do: url
  defp artwork_backdrop(_absent), do: nil

  @doc """
  The gap banner's rejected list (UIDR-022), shaped for the shared
  alternatives panel: one `PlanBoard.Alternative` per rejected corpus
  candidate, carrying the muted reason line for the gate the run's
  search failed it on. Suspicious rows sink to the bottom; the rest are
  grouped by reason in gate order, most seeders first within a reason,
  then by name — so a series' hundred releases read as a few runs of one
  reason each, with a show's episodes in order.
  """
  @spec rejected_items(GapEvidence.t()) :: [PlanBoard.Alternative.t()]
  def rejected_items(%GapEvidence{rejected: rejected}) do
    rejected
    |> Enum.sort_by(&{&1.reason == :red_flag, Rejection.rank(&1.reason), -(&1.seeders || 0), &1.title})
    |> Enum.map(fn candidate ->
      %PlanBoard.Alternative{
        guid: candidate.guid,
        title: candidate.title,
        quality: candidate.quality,
        seeders: candidate.seeders,
        size_bytes: candidate.size_bytes,
        reason: Rejection.label(candidate.reason),
        suspicious?: candidate.reason == :red_flag
      }
    end)
  end

  @rejected_page 100

  @doc """
  The rejected list as the panel draws it: the first #{@rejected_page} rows and the
  count of those left off. A series can reject several hundred releases
  and the panel is drawn on the TV, so it is cut, never paged — the
  evidence line above already counts every one by reason.
  """
  @spec rejected_page([PlanBoard.Alternative.t()]) :: {[PlanBoard.Alternative.t()], non_neg_integer()}
  def rejected_page(items) when is_list(items) do
    {shown, rest} = Enum.split(items, @rejected_page)
    {shown, length(rest)}
  end

  @doc """
  The board's one verdict slot (UIDR-029 as amended 2026-11-06): the
  sentence over the lines, whatever the plan's state. While planning,
  `GapVerdict`'s searching world (or the wanted count before the first
  broadcast); once ready, the gap verdict's world when there is one,
  else the clean sentence; once committed, where the download went.
  `tone` colours the sentence only when something is missing — the
  below-preference world's decision row already carries its blue.
  """
  @spec verdict(PlanBoard.t(), GapVerdict.t() | nil) :: %{
          headline: String.t(),
          evidence_line: String.t() | nil,
          tone: :warning | :success | nil,
          planning?: boolean()
        }
  def verdict(%PlanBoard{status: :committed}, _gap_verdict) do
    %{
      headline: "Approved — now on the Activity tab.",
      evidence_line: nil,
      tone: :success,
      planning?: false
    }
  end

  def verdict(%PlanBoard{status: :planning} = board, gap_verdict) do
    headline =
      case gap_verdict do
        %GapVerdict{headline: headline} -> headline
        nil -> "Planning · #{board.wanted} #{if board.movie?, do: "film", else: "episodes"} wanted"
      end

    %{headline: headline, evidence_line: nil, tone: nil, planning?: true}
  end

  def verdict(%PlanBoard{} = board, nil) do
    headline =
      if board.movie?,
        do: "Found at your quality preference.",
        else: "Everything you asked for was found."

    %{headline: headline, evidence_line: nil, tone: nil, planning?: false}
  end

  def verdict(%PlanBoard{}, %GapVerdict{} = gap_verdict) do
    %{
      headline: gap_verdict.headline,
      evidence_line: gap_verdict.evidence_line,
      tone: if(gap_verdict.world != :below_preference, do: :warning),
      planning?: false
    }
  end

  @doc """
  The board ticker's line for a `PlanEvents.SearchActivity` — same
  honesty rule as the gap banner: a zero-result live search during an
  outage reports the outage, never "0 found". `outage` is
  `ViewModels.SearchOutage.reason/0`'s sentence, or nil.
  """
  @spec search_activity_line(PlanEvents.SearchActivity.t(), String.t() | nil) :: String.t()
  def search_activity_line(%PlanEvents.SearchActivity{} = activity, outage) do
    case {activity.outcome, activity.result_count, outage} do
      {:error, _count, _outage} ->
        "Search failed: #{SearchTerms.label(activity.term)}"

      {:corpus, count, _outage} ->
        "#{SearchTerms.label(activity.term)} — #{count} known from an earlier search"

      {:live, 0, outage} when not is_nil(outage) ->
        "Searched: #{SearchTerms.label(activity.term)} — couldn't reach any indexer"

      {:live, count, _outage} ->
        "Searched: #{SearchTerms.label(activity.term)} — #{count} found"
    end
  end

  @doc """
  Whether Auto-grab has taken an empty plan's request: a ready movie
  board with nothing found whose title is at Grab. Release tracking
  then looks for the film until a release exists and plans it itself,
  so the draft has no job left and the board's foot offers to close it
  in one press. Never a series: Auto-grab there starts from what is
  still to air, and the plan asked for episodes that have aired.
  """
  @spec hand_over?(PlanBoard.t(), TitleIntent.rung() | nil) :: boolean()
  def hand_over?(%PlanBoard{movie?: true} = board, rung),
    do: PlanBoard.empty?(board) and TitleIntent.grabs?(rung)

  def hand_over?(%PlanBoard{}, _rung), do: false
end
