defmodule MediaCentaur.Search.SearchTermsTest do
  use MediaCentaur.Case, async: true

  alias MediaCentaur.Search.{Criteria, SearchTerms}

  defp show(attrs \\ %{}) do
    struct!(%Criteria{type: :tmdb, tmdb_type: :tv, title: "Sample Show"}, attrs)
  end

  defp movie(attrs \\ %{}) do
    struct!(%Criteria{type: :tmdb, tmdb_type: :movie, title: "Sample Movie", year: 2010}, attrs)
  end

  describe "scope constructors" do
    test "series_terms/1 is the one broad term" do
      assert SearchTerms.series_terms(show()) == ["Sample Show"]
    end

    test "apostrophes are stripped from every term (scene names carry none)" do
      tagged_show = show(%{title: "Sample's Show"})

      assert SearchTerms.series_terms(tagged_show) == ["Samples Show"]

      assert SearchTerms.season_terms(tagged_show, [1]) == [
               "Samples Show Season 1",
               "Samples Show S01"
             ]

      assert SearchTerms.episode_terms(tagged_show, [{1, 2}]) == ["Samples Show S01E02"]

      assert SearchTerms.movie_terms(movie(%{title: "Sample's Movie"})) == [
               "Samples Movie 2010",
               "Samples Movie"
             ]
    end

    test "season_terms/2 emits both text forms per season, in order" do
      assert SearchTerms.season_terms(show(), [1, 3]) == [
               "Sample Show Season 1",
               "Sample Show S01",
               "Sample Show Season 3",
               "Sample Show S03"
             ]
    end

    test "episode_terms/2 emits one zero-padded term per unit" do
      assert SearchTerms.episode_terms(show(), [{1, 2}, {10, 11}]) == [
               "Sample Show S01E02",
               "Sample Show S10E11"
             ]
    end
  end

  describe "movie terms" do
    test "a movie's original title is one more phrasing, broadest last" do
      assert SearchTerms.movie_terms(movie(%{original_title: "Le Fabuleux Destin de Sample"})) == [
               "Sample Movie 2010",
               "Sample Movie",
               "Le Fabuleux Destin de Sample"
             ]
    end

    test "an original title matching the canonical one adds no term" do
      assert SearchTerms.movie_terms(movie(%{title: "Noémie", year: 2001, original_title: "Noemie"})) ==
               ["Noemie 2001", "Noemie"]
    end

    test "movie terms fall back from the year term to the year-less term" do
      # Release years drift (festival premiere vs theatrical) — the
      # year-less term keeps a wrong year from becoming a silent miss.
      assert SearchTerms.movie_terms(movie()) == ["Sample Movie 2010", "Sample Movie"]
    end
  end

  describe "a title in a script releases are not named in" do
    # Release names are Latin-spelled. A title with no Latin spelling is
    # not a name a release carries, so it is neither searched nor used
    # to build a term.
    test "a non-Latin original title adds no term" do
      assert SearchTerms.movie_terms(movie(%{original_title: "サンプル映画"})) ==
               ["Sample Movie 2010", "Sample Movie"]
    end

    test "a non-Latin canonical title is replaced by the Latin original" do
      criteria = %{title: "サンプル映画", original_title: "Sanpuru Eiga"}

      assert SearchTerms.movie_terms(movie(criteria)) == ["Sanpuru Eiga 2010", "Sanpuru Eiga"]
      assert SearchTerms.series_terms(show(criteria)) == ["Sanpuru Eiga"]
      assert SearchTerms.episode_terms(show(criteria), [{1, 2}]) == ["Sanpuru Eiga S01E02"]
    end

    test "a title with no Latin name at all has no name terms" do
      criteria = %{title: "サンプル映画", original_title: nil}

      assert SearchTerms.movie_terms(movie(criteria)) == []
      assert SearchTerms.series_terms(show(criteria)) == []
      assert SearchTerms.season_terms(show(criteria), [1]) == []
      assert SearchTerms.episode_terms(show(criteria), [{1, 2}]) == []
    end
  end

  describe "the id term" do
    test "a movie with an IMDb id is searched by it first" do
      assert SearchTerms.movie_terms(movie(%{imdb_id: "tt0000001"})) ==
               ["{ImdbId:tt0000001}", "Sample Movie 2010", "Sample Movie"]
    end

    test "a movie with no Latin name is searched by its id alone" do
      criteria = movie(%{title: "サンプル映画", imdb_id: "tt0000001"})

      assert SearchTerms.movie_terms(criteria) == ["{ImdbId:tt0000001}"]
    end

    test "an id that is not an IMDb id adds no term" do
      assert SearchTerms.movie_terms(movie(%{imdb_id: "0000001"})) ==
               ["Sample Movie 2010", "Sample Movie"]
    end

    test "id_term?/1 tells an id term from a name" do
      assert SearchTerms.id_term?("{ImdbId:tt0000001}")
      refute SearchTerms.id_term?("Sample Movie 2010")
    end

    test "label/1 is how a term reads to a person" do
      assert SearchTerms.label("{ImdbId:tt0000001}") == "IMDb id tt0000001"
      assert SearchTerms.label("Sample Movie 2010") == "Sample Movie 2010"
    end
  end

  describe "search_opts/1" do
    test "scopes every term to the category its media type implies" do
      assert SearchTerms.search_opts(show()) == [categories: :tv]
      assert SearchTerms.search_opts(movie()) == [categories: :movie]
    end
  end
end
