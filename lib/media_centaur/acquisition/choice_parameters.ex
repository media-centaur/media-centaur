defmodule MediaCentaur.Acquisition.ChoiceParameters do
  @moduledoc """
  What is wanted, for one choice of releases (`Acquisition.Choosing`):
  the title, the units of it, the releases known not to work, and the
  bounds an automatic choice keeps to.

  A caller supplies what only it knows: the title's identity criteria
  (`Plans.MatchCriteria`), the units, the excluded release guids, and
  its own criteria map, which may lower or cap the quality for this
  title. `build/4` reads everything else where the parameters are built, so no
  caller can pass a fact about the title or leave one out:

  - the matching facts on the identity (`StoredFacts.stamp/1`);
  - each episode's air date (`StoredFacts.air_dates/2`), for
    `CoverageGuard`;
  - the season sizes and the pack threshold (`SearchOrder.fit_prefs/2`),
    for `Plans.Fit`;
  - the quality bounds and the size preference
    (`AutoGrabSettings.release_prefs/2`).

  A series or season the TMDB store has never held is asked for once
  first (`StoredFacts.ensure_stored/2`); what stays unknown is answered
  for by each reader.

  ## Units

  An episode is `{season, episode}`. A film is one whole thing, the unit
  `:film`, with no spans and no air dates. `unit/2` names the unit of a
  record that stores a season and an episode number.
  """

  alias MediaCentaur.Acquisition.{AutoGrabSettings, Planner, StoredFacts}
  alias MediaCentaur.Acquisition.Plans.SearchOrder
  alias MediaCentaur.Search.{Criteria, ReleaseCoverage}

  @enforce_keys [:identity, :units, :excluded, :air_dates, :prefs]
  defstruct [:identity, :units, :excluded, :air_dates, :prefs]

  @type unit :: ReleaseCoverage.unit() | :film

  @type t :: %__MODULE__{
          identity: Criteria.t(),
          units: [unit()],
          excluded: MapSet.t(String.t()),
          air_dates: %{ReleaseCoverage.unit() => Date.t() | nil},
          prefs: Planner.prefs()
        }

  @doc """
  The parameters for `units` of the title `identity` names, leaving out the
  `excluded` release guids, within the quality bounds of `bounds` (a
  plan's or a pursuit's criteria map, or `nil`) over the settings.
  """
  @spec build(Criteria.t(), [unit()], MapSet.t(String.t()), map() | nil) :: t()
  def build(
        %Criteria{type: :tmdb, tmdb_type: :tv, tmdb_id: tmdb_id} = identity,
        units,
        %MapSet{} = excluded,
        bounds
      ) do
    :ok = StoredFacts.ensure_stored(tmdb_id, units |> Enum.map(&elem(&1, 0)) |> Enum.uniq())

    %__MODULE__{
      identity: StoredFacts.stamp(identity),
      units: units,
      excluded: excluded,
      air_dates: StoredFacts.air_dates(tmdb_id, units),
      prefs: prefs(identity, bounds)
    }
  end

  def build(%Criteria{type: :tmdb, tmdb_type: :movie} = identity, units, %MapSet{} = excluded, bounds) do
    %__MODULE__{
      identity: StoredFacts.stamp(identity),
      units: units,
      excluded: excluded,
      air_dates: %{},
      prefs: prefs(identity, bounds)
    }
  end

  @doc "The unit a stored season and episode number name: an episode, or the film when there is neither."
  @spec unit(pos_integer() | nil, pos_integer() | nil) :: unit()
  def unit(nil, nil), do: :film
  def unit(season, episode) when is_integer(season) and is_integer(episode), do: {season, episode}

  defp prefs(%Criteria{} = identity, bounds) do
    settings = AutoGrabSettings.load()

    Map.merge(
      AutoGrabSettings.release_prefs(bounds, settings),
      SearchOrder.fit_prefs(identity, settings)
    )
  end
end
