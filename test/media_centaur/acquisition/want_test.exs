defmodule MediaCentaur.Acquisition.WantTest do
  use MediaCentaur.DataCase, async: false

  alias MediaCentaur.Acquisition.Plans.MatchCriteria
  alias MediaCentaur.Acquisition.Want
  alias MediaCentaur.TMDB.TitleIdentity

  defp series_identity do
    MatchCriteria.from(TitleIdentity.new(%{tmdb_type: :tv, tmdb_id: "246810", title: "Sample Show"}))
  end

  defp film_identity do
    MatchCriteria.from(
      TitleIdentity.new(%{tmdb_type: :movie, tmdb_id: "246813", title: "Sample Movie", year: 2005})
    )
  end

  describe "build/4 for episodes" do
    setup do
      :ok = create_stored_series("246810", %{1 => 3, 2 => 10})
    end

    test "reads the title's season sizes and the episodes' air dates from the TMDB store" do
      want = Want.build(series_identity(), [{1, 1}, {2, 4}], MapSet.new(), nil)

      assert want.prefs.span_sizes == %{"1" => 3, "2" => 10}
      assert %{{1, 1} => %Date{}, {2, 4} => %Date{}} = want.air_dates
    end

    test "carries the identity with the title's matching facts on it" do
      want = Want.build(series_identity(), [{1, 1}], MapSet.new(), nil)

      assert want.identity.title == "Sample Show"
      assert want.identity.season_count == 2
    end

    test "reads the quality bounds from the caller's criteria over the settings" do
      default = Want.build(series_identity(), [{1, 1}], MapSet.new(), nil)
      lowered = Want.build(series_identity(), [{1, 1}], MapSet.new(), %{"min_quality" => "480p"})

      assert lowered.prefs.min_quality == "480p"
      assert default.prefs.min_quality != "480p"
      assert default.prefs.pack_min_fit == 0.75
    end

    test "keeps the units and the releases left out as given" do
      want = Want.build(series_identity(), [{1, 2}], MapSet.new(["tried"]), nil)

      assert want.units == [{1, 2}]
      assert want.excluded == MapSet.new(["tried"])
    end
  end

  describe "build/4 for a film" do
    test "has no spans and no air dates" do
      want = Want.build(film_identity(), [:film], MapSet.new(), nil)

      assert want.units == [:film]
      assert want.prefs.span_sizes == %{}
      assert want.air_dates == %{}
    end
  end

  describe "unit/2" do
    test "names an episode by its season and number, and a film as the film" do
      assert Want.unit(2, 4) == {2, 4}
      assert Want.unit(nil, nil) == :film
    end
  end
end
