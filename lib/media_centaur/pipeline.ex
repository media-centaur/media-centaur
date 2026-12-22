defmodule MediaCentaur.Pipeline do
  use Boundary,
    deps: [
      # The importer asks acquisition whether a landing file was asked
      # for, and as what — see `Acquisition.GrabProvenance`. Without it
      # the two ends of the flow never meet: we search with one identity
      # and file under another, with nothing comparing them.
      MediaCentaur.Acquisition,
      MediaCentaur.FlagSupervisor,
      MediaCentaur.TMDB,
      MediaCentaur.Library,
      MediaCentaur.Retention,
      MediaCentaur.Watcher,
      MediaCentaur.EpisodeMapping,
      MediaCentaur.Review,
      # Discovery queues a file only while TMDB is available, and announces
      # waiting files again on the two events that make it so.
      MediaCentaur.IntegrationAvailability,
      MediaCentaur.IntegrationHealth,
      # `Supervisor.set_enabled/1` persists the start flag (`Settings.Services`).
      MediaCentaur.Settings
    ],
    exports: [
      Discovery,
      ExtraRederive,
      # Exported beside Discovery for the same reason: the Status page reads
      # each pipeline's declared processor width to show its slot count.
      Image,
      Image.Stats,
      Image.Supervisor,
      ImageQueue,
      ImageRefresh,
      ImageRepair,
      Stats,
      Supervisor,
      TmdbProjection,
      TmdbReferences
    ]

  @moduledoc """
  Boundary anchor for the ingestion Pipeline context.

  The pipeline is implemented as a Broadway topology under
  `MediaCentaur.Pipeline.*` (Discovery, Import, Stages, Image). This module
  exists to host the `use Boundary` declaration; there is no public facade
  function — pipeline interaction is exclusively via PubSub topics declared
  in `MediaCentaur.Topics`.
  """
end
