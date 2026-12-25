defmodule MediaCentaur.Search do
  use Boundary,
    deps: [
      MediaCentaur.Capabilities,
      MediaCentaur.EpisodeMapping,
      MediaCentaur.ErrorReports,
      MediaCentaur.HttpClient,
      MediaCentaur.IntegrationAvailability,
      MediaCentaur.Settings
    ],
    exports: [
      Assessment,
      CourCoverage,
      CourQueries,
      Criteria,
      IncidentContext,
      IndexerHealth,
      ProbeJob,
      Prowlarr,
      ProwlarrAvailability,
      QueryBuilder,
      QueryExpander,
      TitleForm,
      Quality,
      ReleaseCoverage,
      PickerOrder,
      ReleasePreference,
      ReleaseRedFlags,
      SearchResult,
      SearchTerms,
      TitleMatcher
    ]

  @moduledoc """
  Stateless Prowlarr-facing search boundary.

  Owns:

    * **Prowlarr client** — `Prowlarr` issues authenticated requests
      to the configured Prowlarr instance and parses indexer
      responses into `SearchResult` structs.
    * **Query construction** — `QueryBuilder` and `QueryExpander`
      assemble TMDB-derived inputs into the search-string variants
      that Prowlarr supports.
    * **Result classification** — `Quality` and `TitleMatcher` rank
      and filter results into the windows pursuits can act on.

  In-flight search *UX* state is deliberately not here — it lives in
  `MediaCentaurWeb.DownloadsLive.SearchSession` (web-layer UI
  infrastructure). This boundary stays pure operations.

  ## Where to start

  * `Search.Prowlarr.search/3` and `grab/2` — the indexer-facing entry
    points; `MediaCentaur.Acquisition.search/2` gates them on
    configuration for grab callers.

  The `use Boundary` declaration above is the dependency list; the
  configured-gate on Prowlarr lives with the callers (`Acquisition`,
  `IntegrationHealth`), not here.

  Search holds **no durable state** — every value flowing through
  this boundary is a runtime struct. `acquisition_grabs` and the
  Pursuits aggregate are Acquisition's concerns. Search's job is to
  answer "given these inputs, what Prowlarr results exist?" and
  hand the answer back.

  ## Topics

  Consumes nothing and emits nothing — `Topics.acquisition_search/0`
  broadcasts moved to the web layer with `SearchSession`.
  """
end
