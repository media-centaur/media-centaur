defmodule MediaCentaurWeb.StatusLive.HealthBoard do
  @moduledoc """
  Pure view-model helpers for the Subsystem Health Board. Turns the
  `ErrorReports` store rollups into renderable per-subsystem view-models.
  No DB, no rendering — unit-tested in isolation (ADR-030).

  **Scheduled convergence — `:http` is a lens, not a subsystem.** Every other
  tile's description names a capability; this one names a layer. Its log panel
  shows requests made *on behalf of* TMDB, Downloads, Social and Updates, so
  one subsystem's failure can legitimately appear in two tiles' logs. Not
  wrong enough to remove — it has real health of its own. The next time this
  tile vocabulary is revisited, decide explicitly whether cross-cutting lenses
  get their own row or a different visual treatment.
  """

  @board_subsystems [
    :watcher,
    :pipeline,
    :tmdb,
    :http,
    :playback,
    :library,
    :acquisition,
    :social,
    :self_update,
    :system
  ]

  @labels %{
    watcher: "File watching",
    pipeline: "Media import",
    tmdb: "Metadata",
    http: "Connections",
    playback: "Playback",
    library: "Library",
    acquisition: "Downloads",
    social: "Social",
    self_update: "Updates",
    system: "System"
  }

  @glyphs %{
    watcher: "hero-eye",
    pipeline: "hero-arrow-down-on-square-stack",
    tmdb: "hero-film",
    http: "hero-globe-alt",
    playback: "hero-play-circle",
    library: "hero-rectangle-stack",
    acquisition: "hero-arrow-down-tray",
    social: "hero-users",
    self_update: "hero-arrow-down-circle",
    system: "hero-cpu-chip"
  }

  # Plain-language briefing for each subsystem: what it is responsible for and
  # what the experience degrades to when it isn't working. Shown at the top of
  # the drill-in so the board reads as an explanation, not just a status light.
  # One tight lede per subsystem: what it does, and — only when genuinely
  # non-obvious — what depends on it or how to recover. Consequences the
  # reader can infer from the first sentence are deliberately omitted.
  @descriptions %{
    watcher:
      "Watches your media folders and hands new files to media import. " <>
        "If it stalls, a manual scan picks up what it missed.",
    pipeline: "Turns new files into identified library entries with artwork.",
    tmdb: "Fetches metadata and artwork from The Movie Database.",
    http:
      "Every request Media Centaur makes to another server — TMDB, Prowlarr, " <>
        "your download client, GitHub — and how often the cache answered instead.",
    playback:
      "Tracks playback and records watch progress — " <>
        "resume points and Continue Watching feed off it.",
    library: "The catalog itself — titles, files, and watch state.",
    acquisition:
      "Runs downloads through Prowlarr and your download client, " <>
        "then links finished files into the library.",
    social:
      "Your identity, your relays, and the reviews, watched titles and listings that travel between you and your friends.",
    self_update: "Checks for new releases and applies in-app updates.",
    system: "Runtime health, plus anything not owned by another subsystem."
  }

  # Which configurable prerequisites each subsystem needs before it can do
  # any work at all, in the order a person supplies them. A subsystem absent
  # from this map always runs (`:library`, `:system`), so it is never
  # dormant. Media import needs a tested TMDB key as well as a directory:
  # Discovery queues a file only while TMDB is available.
  @prerequisite %{
    watcher: [:media_dirs],
    pipeline: [:media_dirs, :tmdb_ready],
    tmdb: [:tmdb],
    acquisition: [:acquisition],
    social: [:social]
  }

  # The feature a subsystem belongs to (ADR-081). A subsystem absent from
  # this map is the app's own and always shows; one whose feature is off
  # leaves the board, and its drill-in is the feature's off state.
  @feature %{
    social: :social,
    acquisition: :acquisition
  }

  # The one action that supplies a missing prerequisite. Named for the
  # destination the reader has to reach, not for the mechanism.
  @remedies %{
    media_dirs: "Add a media directory under Settings → Library.",
    tmdb: "Add a TMDB API key under Settings → TMDB.",
    tmdb_ready:
      "Save a TMDB API key under Settings → TMDB. Files in your media directories are imported once its test passes.",
    acquisition: "Connect Prowlarr and a download client under Settings → Acquisition.",
    social: "Add a relay under Settings → Social."
  }

  alias MediaCentaur.Console.Filter
  alias MediaCentaur.ErrorReports.Bucket
  alias MediaCentaur.Log.Component
  alias MediaCentaurWeb.StatusLive.SubsystemView

  @spec board_subsystems() :: [atom()]
  def board_subsystems, do: @board_subsystems

  @doc "The feature a subsystem belongs to, or nil for one of the app's own."
  @spec feature(atom()) :: atom() | nil
  def feature(component), do: Map.get(@feature, component)

  @doc "The board's tiles whose feature, if any, is on."
  @spec visible([SubsystemView.t()], MapSet.t(atom())) :: [SubsystemView.t()]
  def visible(board, features) do
    Enum.filter(board, fn %{component: component} -> visible?(component, features) end)
  end

  @doc "Whether a subsystem shows: the app's own always, a feature's while the feature is on."
  @spec visible?(atom(), MapSet.t(atom())) :: boolean()
  def visible?(component, features) do
    case feature(component) do
      nil -> true
      feature -> feature in features
    end
  end

  @doc """
  Builds the ordered list of subsystem tile view-models from all buckets.

  `dormant` is the map from `dormant_components/1`. Dormancy only ever
  replaces an otherwise-healthy tile: a subsystem that has actually failed
  reports the failure, configured or not.
  """
  @spec build_board([Bucket.t()], %{atom() => atom()}) :: [SubsystemView.t()]
  def build_board(buckets, dormant) do
    grouped = group_buckets(buckets)

    Enum.map(@board_subsystems, fn component ->
      %{state: state, error_count: error_count, warning_count: warning_count} =
        tile_state(grouped[component])

      resolved = resolve_state(state, component, dormant)

      %SubsystemView{
        component: component,
        label: label(component),
        glyph: glyph(component),
        state: resolved,
        missing: if(resolved == :dormant, do: Map.fetch!(dormant, component)),
        error_count: error_count,
        warning_count: warning_count
      }
    end)
  end

  @doc """
  Groups buckets by board subsystem. Framework/unknown components fold under
  `:system`. Every board subsystem is present with at least an empty list.
  """
  @spec group_buckets([Bucket.t()]) :: %{atom() => [Bucket.t()]}
  def group_buckets(buckets) do
    base = Map.new(@board_subsystems, &{&1, []})

    buckets
    |> Enum.group_by(fn %Bucket{component: c} -> normalize(c) end)
    |> then(&Map.merge(base, &1))
  end

  @type tile_state :: %{
          state: :ok | :warning | :error,
          error_count: non_neg_integer(),
          warning_count: non_neg_integer()
        }

  @doc "Derives a tile's health state from its buckets. critical+error => :error."
  @spec tile_state([Bucket.t()]) :: tile_state()
  def tile_state(buckets) do
    error_count = Enum.count(buckets, &(&1.severity in [:error, :critical]))
    warning_count = Enum.count(buckets, &(&1.severity == :warning))

    state =
      cond do
        error_count > 0 -> :error
        warning_count > 0 -> :warning
        true -> :ok
      end

    %{state: state, error_count: error_count, warning_count: warning_count}
  end

  @spec label(atom()) :: String.t()
  def label(component), do: Map.fetch!(@labels, normalize(component))

  @spec glyph(atom()) :: String.t()
  def glyph(component), do: Map.fetch!(@glyphs, normalize(component))

  @doc "Plain-language briefing: what the subsystem does and how it degrades if it fails."
  @spec description(atom()) :: String.t()
  def description(component), do: Map.fetch!(@descriptions, normalize(component))

  @doc """
  The subsystems that cannot do any work because a prerequisite is
  missing, each with the first one it lacks. `flags` carries one boolean
  per prerequisite named in `@prerequisite` — `%{media_dirs: bool, tmdb:
  bool, tmdb_ready: bool, acquisition: bool, social: bool}` — supplied by
  the caller so this module stays pure.
  """
  @spec dormant_components(%{optional(atom()) => boolean()}) :: %{atom() => atom()}
  def dormant_components(flags) do
    for {component, prerequisites} <- @prerequisite,
        missing = Enum.find(prerequisites, &(not Map.get(flags, &1, true))),
        into: %{},
        do: {component, missing}
  end

  @doc "The one action that supplies a missing prerequisite (`SubsystemView.missing`)."
  @spec dormant_remedy(atom() | nil) :: String.t() | nil
  def dormant_remedy(prerequisite), do: Map.get(@remedies, prerequisite)

  @doc "Plain-language one-line summary of a tile's state (e.g. `2 errors · 1 warning`)."
  @spec tile_summary(SubsystemView.t()) :: String.t()
  def tile_summary(%SubsystemView{state: :dormant}), do: "Not configured"
  def tile_summary(%SubsystemView{state: :ok}), do: "No issues"

  def tile_summary(%SubsystemView{error_count: error_count, warning_count: warning_count}) do
    [count_phrase(error_count, "error"), count_phrase(warning_count, "warning")]
    |> Enum.reject(&is_nil/1)
    |> Enum.join(" · ")
  end

  @doc """
  The log components whose lines belong to `subsystem`.

  Derived by folding `Log.Component.app/0` through `normalize/1`, so the
  board's fold has exactly one definition and the inverse cannot drift from it.

  Framework components (`:phoenix`, `:ecto`, `:live_view`) are excluded — a
  subsystem panel never shows framework logs. Those stay on `/console`, behind
  the same opt-in that hides them there by default.

  `:self_update` returns `[]`. SelfUpdate's logs were deliberately unified onto
  `:system` (see `MediaCentaur.Log.Component`'s moduledoc), so the Updates tile
  has no log section. That is a declared hole, asserted by test.
  """
  @spec components_for(atom()) :: [atom()]
  def components_for(subsystem) do
    Enum.filter(Component.app(), &(normalize(&1) == subsystem))
  end

  @doc """
  The `%Filter{}` selecting a subsystem's log lines: its components only,
  everything else hidden, `:info` and above.

  The store is lossless by level so `/console` can show `:debug`; the floor is
  applied here, at read time, because a status panel showing SQL debug is noise.
  """
  @spec log_filter(atom()) :: Filter.t()
  def log_filter(subsystem) do
    Filter.new(
      components: Map.new(components_for(subsystem), &{&1, :show}),
      default_component: :hide,
      level: :info
    )
  end

  @doc "True when a subsystem folds more than one component, so lines need a badge to disambiguate."
  @spec multi_component?(atom()) :: boolean()
  def multi_component?(subsystem), do: length(components_for(subsystem)) > 1

  # Dormancy is a statement about capability, not about failure, so it only
  # stands in for `:ok`. Anything that actually went wrong outranks it.
  defp resolve_state(:ok, component, dormant) do
    if Map.has_key?(dormant, component), do: :dormant, else: :ok
  end

  defp resolve_state(state, _component, _dormant), do: state

  defp count_phrase(0, _word), do: nil
  defp count_phrase(1, word), do: "1 #{word}"
  defp count_phrase(n, word), do: "#{n} #{word}s"

  # The wire logs under its own `:nostr` tag but shares the Social board
  # tile — alias it before the generic fold.
  defp normalize(:nostr), do: :social
  # Framework + unknown components fold under :system on the board.
  defp normalize(component) when component in @board_subsystems, do: component
  defp normalize(_), do: :system
end
