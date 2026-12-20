defmodule MediaCentaur.Search.SearchTerms do
  @moduledoc """
  How a search term is spelled — one constructor per scope, the single
  source of truth for every indexer query the app constructs from a
  title. `QueryBuilder` (a pursuit's criteria) and
  `Acquisition.Plans.SearchOrder` (a plan's want) both build their terms
  here, so the two sides of acquisition can never search the same want
  with different strings.

  TV terms come in three scopes: the series title, `Title Season N` +
  `Title SNN` per season, `Title SNNENN` per episode. Movie terms have
  no scope: the id term, `Title year`, the year-less `Title` and the
  film's other release name are alternate phrasings of the same want;
  the caller searches all of them and picks the best of the union.
  Their order still matters, because an exact tie keeps the earlier
  candidate. The names come from `Criteria.release_names/1`, already in
  the form an indexer is asked for (`TitleForm`: scene names carry no
  apostrophes or accents), so no term is ever blank.

  Takes the identity half of a `Criteria` — `title`, `tmdb_type`,
  `year`, `original_title`, `imdb_id`; scope is the caller's argument. Pure — no
  I/O, no DB.
  """

  alias MediaCentaur.Format
  alias MediaCentaur.Search.Criteria

  @type search_term :: String.t()

  @imdb_id ~r/\Att\d+\z/
  @id_term ~r/\A\{ImdbId:(tt\d+)\}\z/

  @doc """
  The Prowlarr/corpus options every term of this title is searched
  with — the category its media type implies, so a title never spends
  the indexer's result page on the books, music and anime that merely
  share a word with it.

  These options are part of the corpus key, so every caller addressing
  the same term must pass **these**. That is why they live beside the
  terms rather than being rebuilt per caller: two callers drifting is
  exactly how one term ends up cached under two keys.
  """
  @spec search_opts(Criteria.t()) :: keyword()
  def search_opts(%Criteria{tmdb_type: :movie}), do: [categories: :movie]
  def search_opts(%Criteria{tmdb_type: :tv}), do: [categories: :tv]

  @doc "The series scope — one term for an all-in-one release."
  @spec series_terms(Criteria.t()) :: [search_term()]
  def series_terms(%Criteria{tmdb_type: :tv} = criteria), do: with_name(criteria, &[&1])

  @doc """
  The season scope — both text forms per season, the long form first.

  Expects unique, ascending seasons.
  """
  @spec season_terms(Criteria.t(), [pos_integer()]) :: [search_term()]
  def season_terms(%Criteria{tmdb_type: :tv} = criteria, seasons) do
    with_name(criteria, fn name ->
      Enum.flat_map(seasons, fn season ->
        ["#{name} Season #{season}", "#{name} S#{Format.pad2(season)}"]
      end)
    end)
  end

  @doc "The episode scope — one term per `{season, episode}` unit."
  @spec episode_terms(Criteria.t(), [{pos_integer(), pos_integer()}]) :: [search_term()]
  def episode_terms(%Criteria{tmdb_type: :tv} = criteria, units) do
    with_name(criteria, fn name ->
      Enum.map(units, fn {season, episode} -> "#{name} #{Format.episode_label(season, episode)}" end)
    end)
  end

  @doc """
  A movie's terms, most exact first: the id term when the film has an
  IMDb id, then `Title year`, the year-less `Title`, and the film's
  other release name when it has one (`Criteria.release_names/1`).

  The id term asks the indexer for the film itself, whatever its
  releases are named. Measured against a live indexer (2026-12-20) it
  returned only the film's releases, three of them under a name the
  title terms did not reach. An indexer that cannot search by id
  answers the name terms, which is why they stay.

  Release groups tag a film with whichever year their source used
  (festival premiere vs theatrical), so the year term routinely matches
  a handful of releases while better copies sit only behind the
  year-less one — which is why callers search every term rather than
  stopping at the first that hits. No year → no year term. A film with
  no Latin name has no name terms.
  """
  @spec movie_terms(Criteria.t()) :: [search_term()]
  def movie_terms(%Criteria{tmdb_type: :movie} = criteria),
    do: id_terms(criteria) ++ movie_name_terms(Criteria.release_names(criteria), criteria.year)

  defp movie_name_terms([], _year), do: []
  defp movie_name_terms(names, nil), do: names

  defp movie_name_terms([name | other_names], year) when is_integer(year),
    do: ["#{name} #{year}", name | other_names]

  @doc """
  Whether `term` is an id term — Prowlarr's own `{ImdbId:tt…}` spelling —
  rather than a name. `Prowlarr.search/2` sends one as a typed search.
  """
  @spec id_term?(search_term()) :: boolean()
  def id_term?(term) when is_binary(term), do: String.match?(term, @id_term)

  @doc "How a term reads to a person: an id term as the id it names, a name as itself."
  @spec label(search_term()) :: String.t()
  def label(term) when is_binary(term) do
    case Regex.run(@id_term, term) do
      [_term, imdb_id] -> "IMDb id #{imdb_id}"
      nil -> term
    end
  end

  defp id_terms(%Criteria{imdb_id: imdb_id}) when is_binary(imdb_id) do
    if String.match?(imdb_id, @imdb_id), do: ["{ImdbId:#{imdb_id}}"], else: []
  end

  defp id_terms(%Criteria{}), do: []

  # TV terms are built on the title's first release name; a title with
  # none has no term to build.
  defp with_name(%Criteria{} = criteria, build) do
    case Criteria.release_names(criteria) do
      [name | _other_names] -> build.(name)
      [] -> []
    end
  end
end
