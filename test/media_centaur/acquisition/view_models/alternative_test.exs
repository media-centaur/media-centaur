defmodule MediaCentaur.Acquisition.ViewModels.AlternativeTest do
  use MediaCentaur.Case, async: true

  alias MediaCentaur.Acquisition.ViewModels.Alternative
  alias MediaCentaur.Search.{Assessment, Criteria, SearchResult}

  defp result(title), do: %SearchResult{title: title, guid: "guid-1", indexer_id: 1}

  describe "from/2 — the scope shown on the card" do
    test "is the scope the assessment read against the show" do
      criteria = %Criteria{
        type: :tmdb,
        tmdb_type: :tv,
        title: "Sample Show",
        season_number: 1,
        episode_number: 3,
        season_count: 1
      }

      pack = result("[Group] Sample Show (BD 1920x1080 x.264 FLAC)")
      assessment = Assessment.assess(pack, criteria, scope: :covering)

      assert %Alternative{scope: :series} = Alternative.from(pack, assessment)
    end

    test "is read from the name alone for a release assessed against no show" do
      assert %Alternative{scope: {:season, 1}} =
               Alternative.from(result("Sample.Show.S01.1080p.WEB-DL"), %Assessment{reasons: []})

      assert %Alternative{scope: :unknown} =
               Alternative.from(result("[Group] Sample Show (BD 1920x1080 x.264 FLAC)"), %Assessment{
                 reasons: []
               })
    end

    test "a movie's assessment carries no coverage scope" do
      assert %Alternative{scope: :unknown} =
               Alternative.from(result("Sample.Movie.2010.1080p.WEB-DL"), %Assessment{
                 reasons: [],
                 scope: :movie
               })
    end
  end

  describe "from/2 — the marks on the card" do
    test "a release carrying another episode's title is marked, a clean one is not" do
      release = result("Sample.Show.S01E03.The.Second.One.1080p.WEB-DL")

      assert %Alternative{misnumbered?: true, suspicious?: false} =
               Alternative.from(release, %Assessment{reasons: [:numbering]})

      assert %Alternative{misnumbered?: false} = Alternative.from(release, %Assessment{reasons: []})
    end
  end
end
