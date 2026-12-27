defmodule MediaCentaurWeb.ViewModel.EpisodeRow do
  @moduledoc """
  Tagged-struct ADT for the rows of a TV-series season, as consumed by
  `MediaCentaurWeb.Components.Detail.SeasonList`.

  "Episode list" names the data — `MediaCentaur.Library.Season`'s stored
  list of the episodes TMDB says a season has. These are the rows that
  list produces once it is joined against the files on disk, which is
  why they are rows and not list items.

  Three variants:

    * `Library` — a real `MediaCentaur.Library.Episode` we have a file
      for. Every episode is its own row, also when one file holds
      several. Carries its progress record, whose watched mark and
      viewing in flight the renderer reads, and a precomputed
      `is_resume_target`.
    * `Missing` — an episode that has aired (or carries no air date)
      that the library has no file for, and that nothing is already
      acquiring. Actionable: clicking it downloads that episode.
    * `InFlight` — the same, except an active pursuit or a live draft
      plan already claims it. Shown as under way, and not clickable:
      clicking would only draft a plan the claim rules discard.
    * `Upcoming` — an episode that has not aired yet. Rendered muted
      with a date pill, and not focusable — there is nothing to do
      with it.

  The distinction is the air date and nothing else. Until 2026-09-13 it
  was partly the *source*: a release-tracking row for an aired episode
  became `Upcoming{sub_status: :aired_not_in_library}`, so the same
  state rendered as an unclickable pill on a tracked series and as a
  clickable gap on an untracked one.

  These structs are populated by
  `MediaCentaurWeb.ViewModel.SeriesDetail.compose/2`. The component
  pattern-matches on struct type — no tuple ADTs.
  """

  defmodule Library do
    @moduledoc """
    A library episode the user can watch (file present). `progress` holds
    its two facts, the watched mark and the viewing in flight
    (`MediaCentaur.Library.ProgressRecords.watched?/1`, `viewing?/1`);
    `is_resume_target` is precomputed from the title progress.

    The row is one episode: its number, name, length, still and synopsis
    are the episode's own. `playable_item` is the item that plays it, nil
    for an episode with no file. Episodes in one file share the item, and
    with it the watched mark and the viewing in flight; only the first of
    them can be the resume target.
    """

    alias MediaCentaur.Library.EpisodeOrder

    @enforce_keys [:episode, :season_number, :is_resume_target]
    defstruct [:episode, :playable_item, :season_number, :progress, :is_resume_target]

    @type t :: %__MODULE__{
            episode: MediaCentaur.Library.Episode.t(),
            playable_item: EpisodeOrder.Item.t() | nil,
            season_number: non_neg_integer(),
            progress: MediaCentaur.Library.WatchProgress.t() | nil,
            is_resume_target: boolean()
          }
  end

  defmodule Missing do
    @moduledoc """
    An episode that has aired — or carries no air date — that the library
    holds no file for. Two sources produce it: an entry in the season's
    `episode_list`, and a release-tracking row for a tracked series. They
    are the same state, so they are the same row.

    `title` and `air_date` are whatever the producing source knew — a
    release row's title beats a list entry's name, and the row wears an
    "aired 3d ago" pill when it has a date.
    """

    @enforce_keys [:season_number, :episode_number]
    defstruct [:season_number, :episode_number, :title, :air_date]

    @type t :: %__MODULE__{
            season_number: non_neg_integer(),
            episode_number: non_neg_integer(),
            title: String.t() | nil,
            air_date: Date.t() | nil
          }
  end

  defmodule Upcoming do
    @moduledoc """
    An episode that has not aired yet: `air_date` is in the future, or nil
    for a release TMDB has scheduled without dating. Rendered muted with a
    date pill ("in 7d", "May 15", "TBA").

    Aired-but-absent is `Missing`, not a sub-status here.
    """

    @enforce_keys [:season_number, :episode_number]
    defstruct [:season_number, :episode_number, :title, :air_date]

    @type t :: %__MODULE__{
            season_number: non_neg_integer(),
            episode_number: non_neg_integer(),
            title: String.t() | nil,
            air_date: Date.t() | nil
          }
  end

  defmodule InFlight do
    @moduledoc """
    An aired episode the library has no file for that something is
    already getting: an active pursuit's unit, or a unit of a live draft
    plan. `MediaCentaur.Acquisition.Plans.claimed_units/1` decides.

    It is `Missing` with a claim on it, and it is a separate variant
    because the claim changes what the row *does*, not just how it
    looks — there is nothing to click. When the claim goes away (the
    download was stopped) the row becomes `Missing` again; when the file
    lands it becomes `Library`.
    """

    @enforce_keys [:season_number, :episode_number]
    defstruct [:season_number, :episode_number, :title, :air_date]

    @type t :: %__MODULE__{
            season_number: non_neg_integer(),
            episode_number: non_neg_integer(),
            title: String.t() | nil,
            air_date: Date.t() | nil
          }
  end

  @type t :: Library.t() | Missing.t() | InFlight.t() | Upcoming.t()
end
