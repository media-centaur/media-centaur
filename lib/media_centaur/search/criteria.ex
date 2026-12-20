defmodule MediaCentaur.Search.Criteria do
  @moduledoc """
  Search input shape consumed by `MediaCentaur.Search.TitleMatcher`.

  Decouples Search from any specific Acquisition concept: callers
  (currently `Acquisition.Pursuits.Recipe`) project their domain
  shape into this struct before crossing the Search boundary.

  Keeping this struct in Search inverts the dependency cleanly —
  Search does not need to know what a Pursuit / Recipe is; it just
  needs "the criteria I am matching results against".
  """

  alias MediaCentaur.Search.TitleForm

  @enforce_keys [:type, :title]
  defstruct [
    :type,
    :title,
    :tmdb_type,
    :season_number,
    :episode_number,
    :year,
    :manual_query,
    :run,
    :imdb_id,
    :tmdb_id,
    :tvdb_id,
    :original_title,
    :available_from,
    :retail_from,
    :season_count,
    spine: [],
    origin_country: []
  ]

  @type type :: :tmdb | :prowlarr_query
  @type tmdb_type :: :movie | :tv

  @type t :: %__MODULE__{
          type: type(),
          title: String.t(),
          tmdb_type: tmdb_type() | nil,
          season_number: integer() | nil,
          episode_number: integer() | nil,
          year: integer() | nil,
          manual_query: String.t() | nil,
          # The broadcast run (cour) this residual belongs to, when it is
          # a *later* run — a `CourSegmentation` run map. Drives
          # cour-aware query generation (`QueryBuilder`). Nil / first run
          # → the regular `Season N` queries.
          run: map() | nil,
          # External identity of the wanted title, as TMDB spells it —
          # the exact answer `TitleMatcher` prefers over parsing a
          # release name. Nil where TMDB supplied none (or the plan
          # predates the resolve seam), which leaves the title + year
          # heuristic in charge for that criteria.
          imdb_id: String.t() | nil,
          tmdb_id: String.t() | nil,
          tvdb_id: String.t() | nil,
          # The title in its original language, when TMDB's canonical
          # `title` is a localised one. Release groups name a foreign
          # title either way, so the matcher accepts both and the movie
          # query builder asks for both.
          original_title: String.t() | nil,
          # The date before which no release of the wanted unit can exist:
          # a movie's first release, an episode's air date. A candidate
          # posted earlier is rejected (`Assessment`, `:published_early`).
          # Nil — the caller has no date — rejects nothing.
          available_from: Date.t() | nil,
          # The date before which no retail copy of a movie can exist
          # (`TMDB.ReleaseWindow.retail_from/1`). Between `available_from`
          # and this date only a copy made in a theater is genuine, so a
          # candidate of any other quality posted earlier is rejected
          # under the same reason. Nil rejects nothing more.
          retail_from: Date.t() | nil,
          # The show's count of regular seasons (TV), specials not
          # counted. Decides how a release name with no season marker is
          # read: `Parser.implied_season/1`. Nil — the caller does not
          # know it — reads no such name.
          season_count: pos_integer() | nil,
          # TMDB's episode list for the show (TV), as far as the caller
          # holds it. A single-episode release whose name carries the
          # title of another episode on it is rejected (`Assessment`,
          # `:numbering`). Empty judges nothing.
          spine: [MediaCentaur.EpisodeMapping.SpineNode.t()],
          # TMDB `origin_country` ISO codes for the show (TV only, e.g.
          # `["US"]`). Lets `TitleMatcher` accept scene country tags
          # (`Title.US.S01`) that release groups append to disambiguate
          # same-title remakes. Empty → tags are rejected (unknown origin).
          origin_country: [String.t()]
        }

  @doc """
  The names the title is released under, in the form an indexer is
  asked for (`TitleForm.query/1`): TMDB's canonical title, then the
  original-language one when it is a different name. The one list both
  sides of a search read — `SearchTerms` builds its name terms from it
  and `TitleMatcher` accepts a release named with any of them — so the
  two cannot disagree about what a title is called.

  Release names are Latin-spelled, so a title with no Latin letters or
  digits folds to nothing and is not a name: it is neither searched nor
  matched. Empty when the title has no Latin name at all; such a title
  is found by id (`SearchTerms.movie_terms/1`) or not at all.
  """
  @spec release_names(t()) :: [String.t()]
  def release_names(%__MODULE__{title: title, original_title: original}) do
    [title, original]
    |> Enum.reject(&is_nil/1)
    |> Enum.map(&TitleForm.query/1)
    |> Enum.reject(&(&1 == ""))
    |> Enum.uniq_by(&TitleForm.compare/1)
  end
end
