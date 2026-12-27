defmodule MediaCentaur.Acquisition.PlannerTest do
  use MediaCentaur.Case, async: true

  alias MediaCentaur.Acquisition.Planner
  alias MediaCentaur.Search.SearchResult

  @bounds %{min_quality: "hd_1080p", max_quality: "uhd_4k"}

  # The preferences for a want that is every aired episode of its
  # seasons, so a pack of one of them fits. The fit tests size the
  # seasons themselves (`fit_prefs/2`).
  defp prefs(wanted, overrides \\ %{}) do
    span_sizes = Enum.frequencies_by(wanted, fn {season, _episode} -> Integer.to_string(season) end)
    Map.merge(%{pack_min_fit: 0.75, span_sizes: span_sizes}, Map.merge(@bounds, overrides))
  end

  defp option(guid, scope, attrs \\ []) do
    %Planner.Option{
      result:
        struct(
          %SearchResult{
            title: Keyword.get(attrs, :title, "Sample.Show.#{guid}"),
            guid: guid,
            indexer_id: 1,
            quality: Keyword.get(attrs, :quality, :hd_1080p),
            seeders: Keyword.get(attrs, :seeders, 10),
            grabs: Keyword.get(attrs, :grabs)
          },
          %{}
        ),
      scope: scope,
      coverable: Keyword.get(attrs, :coverable, :all),
      offer_only: Keyword.get(attrs, :offer_only, false)
    }
  end

  defp assigned_guid_for(solution, unit) do
    Enum.find_value(solution.assignments, fn assignment ->
      if unit in assignment.units, do: assignment.result.guid
    end)
  end

  describe "solve/3 — source ladder within a quality tier (ADR-061)" do
    test "fidelity default — remux wins over web-dl and encode even with fewer seeders" do
      wanted = [{1, 1}]

      options = [
        option("webdl", {:episode, 1, 1}, title: "Sample.Show.S01E01.1080p.WEB-DL.H264", seeders: 90),
        option("encode", {:episode, 1, 1}, title: "Sample.Show.S01E01.1080p.BluRay.x265", seeders: 90),
        option("remux", {:episode, 1, 1},
          title: "Sample.Show.S01E01.BluRay.1080p.REMUX.VC-1",
          seeders: 2
        )
      ]

      assert assigned_guid_for(Planner.solve(wanted, options, prefs(wanted)), {1, 1}) == "remux"
    end

    test "space preference — the bluray encode wins and remux drops to last resort" do
      wanted = [{1, 1}]
      prefs = prefs(wanted, %{size_preference: "space"})

      options = [
        option("remux", {:episode, 1, 1},
          title: "Sample.Show.S01E01.BluRay.1080p.REMUX.VC-1",
          seeders: 90
        ),
        option("encode", {:episode, 1, 1}, title: "Sample.Show.S01E01.1080p.BluRay.x265", seeders: 2)
      ]

      assert assigned_guid_for(Planner.solve(wanted, options, prefs), {1, 1}) == "encode"
    end

    test "space preference — a remux-only unit is still assigned, never unfound" do
      wanted = [{1, 1}]
      prefs = prefs(wanted, %{size_preference: "space"})

      options = [
        option("remux", {:episode, 1, 1}, title: "Sample.Show.S01E01.BluRay.1080p.REMUX.VC-1")
      ]

      solution = Planner.solve(wanted, options, prefs)
      assert assigned_guid_for(solution, {1, 1}) == "remux"
      assert solution.unfound == []
    end

    test "resolution tier still dominates source — a 4K encode beats a 1080p remux" do
      wanted = [{1, 1}]

      options = [
        option("remux-1080", {:episode, 1, 1},
          title: "Sample.Show.S01E01.BluRay.1080p.REMUX.VC-1",
          quality: :hd_1080p
        ),
        option("encode-4k", {:episode, 1, 1},
          title: "Sample.Show.S01E01.2160p.BluRay.x265",
          quality: :uhd_4k
        )
      ]

      assert assigned_guid_for(Planner.solve(wanted, options, prefs(wanted)), {1, 1}) == "encode-4k"
    end

    test "seeders still break ties between equal sources" do
      wanted = [{1, 1}]

      options = [
        option("weak", {:episode, 1, 1}, title: "Sample.Show.S01E01.1080p.WEB-DL.A", seeders: 2),
        option("strong", {:episode, 1, 1}, title: "Sample.Show.S01E01.1080p.WEB-DL.B", seeders: 80)
      ]

      assert assigned_guid_for(Planner.solve(wanted, options, prefs(wanted)), {1, 1}) == "strong"
    end

    # Usenet results carry no seeders. The automatic order
    # (`Search.ReleasePreference`) reads grabs for them; the planner
    # ranked on seeders alone, so equal usenet releases fell to pool order.
    test "grabs break ties between equal usenet singles" do
      wanted = [{1, 1}]

      options = [
        option("quiet", {:episode, 1, 1}, seeders: nil, grabs: 3),
        option("popular", {:episode, 1, 1}, seeders: nil, grabs: 400)
      ]

      assert assigned_guid_for(Planner.solve(wanted, options, prefs(wanted)), {1, 1}) == "popular"
    end

    test "grabs break ties between equal usenet packs, and between the packs offered" do
      wanted = [{1, 1}, {1, 2}]

      options = [
        option("quiet-pack", {:season, 1}, seeders: nil, grabs: 3),
        option("popular-pack", {:season, 1}, seeders: nil, grabs: 400)
      ]

      assert [%{result: %{guid: "popular-pack"}}] =
               Planner.solve(wanted, options, prefs(wanted)).assignments

      # The same two packs for one episode of a ten-episode season: offers.
      offers = Planner.solve([{1, 1}], options, fit_prefs(%{"1" => 10})).offers
      assert offers[{1, 1}].result.guid == "popular-pack"
    end

    test "consolidation — between same-breadth packs the better source wins its span" do
      wanted = [{1, 1}, {1, 2}]

      options = [
        option("pack-encode", {:season, 1}, title: "Sample.Show.S01.1080p.BluRay.x265", seeders: 90),
        option("pack-remux", {:season, 1}, title: "Sample.Show.S01.BluRay.1080p.REMUX", seeders: 2)
      ]

      solution = Planner.solve(wanted, options, prefs(wanted))
      assert assigned_guid_for(solution, {1, 1}) == "pack-remux"
      assert assigned_guid_for(solution, {1, 2}) == "pack-remux"
    end
  end

  describe "solve/3 — singles" do
    test "each unit gets its best option; units nothing covers are unfound" do
      wanted = [{1, 1}, {1, 2}, {1, 3}]

      options = [
        option("e1", {:episode, 1, 1}),
        option("e2", {:episode, 1, 2})
      ]

      solution = Planner.solve(wanted, options, prefs(wanted))

      assert assigned_guid_for(solution, {1, 1}) == "e1"
      assert assigned_guid_for(solution, {1, 2}) == "e2"
      assert solution.unfound == [{1, 3}]
    end

    test "health tiebreak — equal quality picks more seeders" do
      wanted = [{1, 1}]

      options = [
        option("weak", {:episode, 1, 1}, seeders: 2),
        option("strong", {:episode, 1, 1}, seeders: 80)
      ]

      assert assigned_guid_for(Planner.solve(wanted, options, prefs(wanted)), {1, 1}) == "strong"
    end

    test "user preference — higher acceptable quality beats seeders" do
      wanted = [{1, 1}]

      options = [
        option("hd", {:episode, 1, 1}, quality: :hd_1080p, seeders: 500),
        option("uhd", {:episode, 1, 1}, quality: :uhd_4k, seeders: 5)
      ]

      assert assigned_guid_for(Planner.solve(wanted, options, prefs(wanted)), {1, 1}) == "uhd"
    end

    test "unacceptable quality is never assigned" do
      wanted = [{1, 1}]

      options = [option("low", {:episode, 1, 1}, quality: nil)]

      solution = Planner.solve(wanted, options, prefs(wanted))
      assert solution.assignments == []
      assert solution.unfound == [{1, 1}]
    end
  end

  describe "solve/3 — coverage across scopes" do
    test "coverage first: a pack covering more wanted units beats higher-quality singles" do
      wanted = [{1, 1}, {1, 2}, {1, 3}]

      options = [
        option("pack", {:season, 1}, quality: :hd_1080p),
        option("e1-uhd", {:episode, 1, 1}, quality: :uhd_4k),
        option("e2-uhd", {:episode, 1, 2}, quality: :uhd_4k)
        # No single for {1,3} — only the pack covers it.
      ]

      solution = Planner.solve(wanted, options, prefs(wanted))

      assert [assignment] = solution.assignments
      assert assignment.result.guid == "pack"
      assert Enum.sort(assignment.units) == [{1, 1}, {1, 2}, {1, 3}]
      assert solution.unfound == []
    end

    test "consolidation beats per-unit quality upgrades: the pack wins even when every unit has a higher-quality single" do
      # Supersedes the original "user preference beats consolidation"
      # rule (campaign plan-solver-consolidation, 2026-06-10): within an
      # acceptable-quality span, the solver never fragments a
      # consolidation for quality — upgrades stay reachable through the
      # plan board's per-release alternatives picker.
      wanted = [{1, 1}, {1, 2}]

      options = [
        option("pack", {:season, 1}, quality: :hd_1080p),
        option("e1-uhd", {:episode, 1, 1}, quality: :uhd_4k),
        option("e2-uhd", {:episode, 1, 2}, quality: :uhd_4k)
      ]

      solution = Planner.solve(wanted, options, prefs(wanted))

      assert [assignment] = solution.assignments
      assert assignment.result.guid == "pack"
      assert Enum.sort(assignment.units) == [{1, 1}, {1, 2}]
    end

    test "the Orville regression: one 4K single must not fragment a season into pack-plus-duplicating-singles" do
      # Real plan, 2026-06-10 (v0.88.1): S2+S3 wanted; both seasons had
      # 1080p packs, S3 also had a 4K E01 single and high-seeder 1080p
      # singles. The old summed-quality ensemble comparison let the lone
      # 4K single veto the S3 pack, then the per-unit pass scattered to
      # whatever had more seeders — 7 grabs, ~11.6 GB of duplicate
      # content. The plan must be exactly the two packs.
      wanted = for episode <- 1..3, do: {2, episode}
      wanted = wanted ++ for episode <- 1..4, do: {3, episode}

      options = [
        option("s2-pack", {:season, 2}, quality: :hd_1080p, seeders: 2),
        option("s3-pack", {:season, 3}, quality: :hd_1080p, seeders: 89),
        # The second S3 pack is load-bearing: it let the old ensemble
        # "cover" the holes between singles, so the singles+pack-b
        # fantasy lineup tied the pack on coverage and beat it on
        # summed quality via the lone 4K single.
        option("s3-pack-b", {:season, 3}, quality: :hd_1080p, seeders: 30),
        option("s3e1-uhd", {:episode, 3, 1}, quality: :uhd_4k, seeders: 2),
        option("s3e2", {:episode, 3, 2}, quality: :hd_1080p, seeders: 589),
        option("s3e4", {:episode, 3, 4}, quality: :hd_1080p, seeders: 531)
      ]

      solution = Planner.solve(wanted, options, prefs(wanted))

      assert solution.unfound == []
      assert solution.assignments |> Enum.map(& &1.result.guid) |> Enum.sort() == ["s2-pack", "s3-pack"]

      # No unit is assigned twice — overlapping grabs are duplicate data.
      assigned_units = Enum.flat_map(solution.assignments, & &1.units)
      assert assigned_units == Enum.uniq(assigned_units)
      assert Enum.sort(assigned_units) == Enum.sort(wanted)
    end

    test "consolidation breaks quality ties: equal-quality pack beats equal-quality singles" do
      wanted = [{1, 1}, {1, 2}]

      options = [
        option("pack", {:season, 1}, quality: :hd_1080p, seeders: 5),
        option("e1", {:episode, 1, 1}, quality: :hd_1080p, seeders: 50),
        option("e2", {:episode, 1, 2}, quality: :hd_1080p, seeders: 50)
      ]

      solution = Planner.solve(wanted, options, prefs(wanted))

      assert [assignment] = solution.assignments
      assert assignment.result.guid == "pack"
    end

    test "an unacceptable-quality pack is filtered; singles carry the season" do
      wanted = [{1, 1}, {1, 2}]

      options = [
        option("pack", {:season, 1}, quality: nil),
        option("e1", {:episode, 1, 1}),
        option("e2", {:episode, 1, 2})
      ]

      solution = Planner.solve(wanted, options, prefs(wanted))

      assert assigned_guid_for(solution, {1, 1}) == "e1"
      assert assigned_guid_for(solution, {1, 2}) == "e2"
    end

    test "a pack only claims the wanted units of its own scope (partial want lists are normal)" do
      wanted = [{1, 2}, {2, 1}]

      options = [
        option("s1-pack", {:season, 1}, quality: :hd_1080p),
        option("s2e1", {:episode, 2, 1})
      ]

      solution = Planner.solve(wanted, options, prefs(wanted))

      assert assigned_guid_for(solution, {1, 2}) == "s1-pack"
      assert assigned_guid_for(solution, {2, 1}) == "s2e1"

      pack_assignment = Enum.find(solution.assignments, &(&1.result.guid == "s1-pack"))
      assert pack_assignment.units == [{1, 2}]
    end

    test "a complete-series option covering everything wins over per-season composition" do
      wanted = [{1, 1}, {1, 2}, {2, 1}, {2, 2}]

      options = [
        option("series", :series, quality: :hd_1080p),
        option("s1-pack", {:season, 1}, quality: :hd_1080p),
        option("s2-pack", {:season, 2}, quality: :hd_1080p)
      ]

      solution = Planner.solve(wanted, options, prefs(wanted))

      assert [assignment] = solution.assignments
      assert assignment.result.guid == "series"
      assert length(assignment.units) == 4
    end
  end

  describe "solve/3 — fit-aware pack gating" do
    # `fit = wanted-in-span / span-total`, from the per-season
    # aired-episode counts; a pack only consolidates/assigns when
    # fit ≥ threshold.

    defp fit_prefs(span_sizes, threshold \\ 0.75) do
      Map.merge(@bounds, %{pack_min_fit: threshold, span_sizes: span_sizes})
    end

    test "one wanted episode of a large season prefers the single, never the series pack" do
      wanted = [{1, 1}]

      options = [
        option("series", :series, quality: :uhd_4k, seeders: 900),
        option("s1-pack", {:season, 1}, quality: :uhd_4k, seeders: 900),
        option("e1", {:episode, 1, 1}, quality: :hd_1080p, seeders: 3)
      ]

      solution = Planner.solve(wanted, options, fit_prefs(%{"1" => 24}))

      assert assigned_guid_for(solution, {1, 1}) == "e1"
      assert solution.unfound == []
      refute Enum.any?(solution.assignments, &(&1.result.guid in ["series", "s1-pack"]))
    end

    test "no single available: the unit is unfound and the covering pack is offered" do
      wanted = [{1, 1}]

      options = [option("s1-pack", {:season, 1}, quality: :hd_1080p)]

      solution = Planner.solve(wanted, options, fit_prefs(%{"1" => 24}))

      assert solution.unfound == [{1, 1}]
      assert solution.assignments == []
      assert solution.offers[{1, 1}].result.guid == "s1-pack"
    end

    test "the offer is the narrowest covering pack, not the broadest" do
      wanted = [{1, 1}]

      options = [
        option("series", :series, quality: :hd_1080p),
        option("s1-pack", {:season, 1}, quality: :hd_1080p)
      ]

      solution = Planner.solve(wanted, options, fit_prefs(%{"1" => 24}))

      assert solution.offers[{1, 1}].result.guid == "s1-pack"
    end

    test "wanting most of the span lets the season pack consolidate" do
      wanted = [{1, 1}, {1, 2}, {1, 3}]

      options = [
        option("s1-pack", {:season, 1}, quality: :hd_1080p),
        option("e1", {:episode, 1, 1}, quality: :uhd_4k),
        option("e2", {:episode, 1, 2}, quality: :uhd_4k)
      ]

      # 3 of 3 aired → fit 1.0 ≥ 0.75: the pack wins its span.
      solution = Planner.solve(wanted, options, fit_prefs(%{"1" => 3}))

      assert [assignment] = solution.assignments
      assert assignment.result.guid == "s1-pack"
      assert Enum.sort(assignment.units) == [{1, 1}, {1, 2}, {1, 3}]
    end

    test "wanting a sparse subset of a large season grabs singles, not the pack" do
      wanted = [{1, 1}, {1, 2}, {1, 3}]

      options = [
        option("s1-pack", {:season, 1}, quality: :hd_1080p),
        option("e1", {:episode, 1, 1}),
        option("e2", {:episode, 1, 2}),
        option("e3", {:episode, 1, 3})
      ]

      # 3 of 24 aired → fit 0.125 < 0.75: singles carry it.
      solution = Planner.solve(wanted, options, fit_prefs(%{"1" => 24}))

      assert solution.assignments |> Enum.map(& &1.result.guid) |> Enum.sort() == ["e1", "e2", "e3"]
      assert solution.unfound == []
    end

    test "fit threshold is inclusive at the boundary" do
      wanted = [{1, 1}, {1, 2}, {1, 3}]
      options = [option("s1-pack", {:season, 1}, quality: :hd_1080p)]

      # 3 of 4 aired → fit 0.75 == threshold: the pack consolidates.
      solution = Planner.solve(wanted, options, fit_prefs(%{"1" => 4}, 0.75))

      assert [assignment] = solution.assignments
      assert assignment.result.guid == "s1-pack"
    end

    test "an episode span is gated by its own breadth, no span_sizes needed" do
      wanted = [{1, 1}, {1, 2}]

      tight = option("tight", {:episodes, 1, 1, 2}, quality: :hd_1080p)
      loose = option("loose", {:episodes, 1, 1, 10}, quality: :uhd_4k, seeders: 900)
      singles = [option("e1", {:episode, 1, 1}), option("e2", {:episode, 1, 2})]

      # tight span: 2 of 2 → fit 1.0 consolidates. loose span: 2 of 10 →
      # fit 0.2 is gated out even though it is broader and higher quality.
      solution = Planner.solve(wanted, [loose, tight | singles], fit_prefs(%{"1" => 24}))

      assert [assignment] = solution.assignments
      assert assignment.result.guid == "tight"
    end

    test "a pack of a season whose size is not known is offered, never taken" do
      wanted = [{1, 1}, {1, 2}, {1, 3}]
      options = [option("s1-pack", {:season, 1}, quality: :hd_1080p)]

      solution = Planner.solve(wanted, options, fit_prefs(%{}))

      assert solution.assignments == []
      assert Enum.all?(wanted, &(solution.offers[&1].result.guid == "s1-pack"))
    end
  end

  describe "solve/3 — coverable allow-list (coverage guard)" do
    # An option's `coverable` set caps which wanted units it may claim,
    # below what its scope would otherwise cover. The plan runner computes
    # it (units a release can physically contain — aired on or before the
    # release was published); the planner just intersects. Default `:all`
    # is the unguarded behaviour every other test relies on.

    test "a season pack does not claim a unit excluded from its coverable set" do
      wanted = [{1, 1}, {1, 2}, {1, 3}, {1, 4}]

      # The pack's scope is the whole season, but it physically contains
      # only E1–E3 (E4 aired after it was published): three of the four
      # aired episodes, which still fits.
      options = [
        option("s1-pack", {:season, 1}, coverable: MapSet.new([{1, 1}, {1, 2}, {1, 3}]))
      ]

      solution = Planner.solve(wanted, options, prefs(wanted))

      assert [assignment] = solution.assignments
      assert assignment.result.guid == "s1-pack"
      assert Enum.sort(assignment.units) == [{1, 1}, {1, 2}, {1, 3}]
      assert solution.unfound == [{1, 4}]
    end

    test "a trimmed unit is unfound, not falsely satisfied, even with no other option" do
      wanted = [{1, 1}]

      # The only candidate cannot physically contain the wanted unit.
      options = [option("early-pack", {:season, 1}, coverable: MapSet.new([]))]

      solution = Planner.solve(wanted, options, prefs(wanted))

      assert solution.assignments == []
      assert solution.unfound == [{1, 1}]
    end

    test "a trimmed-out pack is not offered to the unit it cannot contain" do
      wanted = [{1, 1}]

      # Fit gating would set this season pack aside as an offer, but it
      # physically cannot contain E1 — so it must not even be offered.
      options = [option("s1-pack", {:season, 1}, coverable: MapSet.new([]))]

      solution = Planner.solve(wanted, options, fit_prefs(%{"1" => 24}))

      assert solution.unfound == [{1, 1}]
      assert solution.offers == %{}
    end

    test "coverable narrows the fit numerator so a mostly-uncontainable pack is gated out" do
      wanted = [{1, 1}, {1, 2}, {1, 3}, {1, 4}]

      # Scope covers all 4 wanted of a 4-episode season (fit would be 1.0),
      # but the pack physically contains only E1 → effective fit 0.25 <
      # 0.75, so it is gated out and the single carries E1.
      options = [
        option("s1-pack", {:season, 1}, quality: :uhd_4k, seeders: 900, coverable: MapSet.new([{1, 1}])),
        option("e1", {:episode, 1, 1}, quality: :hd_1080p)
      ]

      solution = Planner.solve(wanted, options, fit_prefs(%{"1" => 4}))

      assert assigned_guid_for(solution, {1, 1}) == "e1"
      assert Enum.sort(solution.unfound) == [{1, 2}, {1, 3}, {1, 4}]
    end

    test "default :all coverable leaves an option's scope coverage unchanged" do
      wanted = [{1, 1}, {1, 2}]
      options = [option("s1-pack", {:season, 1})]

      solution = Planner.solve(wanted, options, prefs(wanted))

      assert [assignment] = solution.assignments
      assert Enum.sort(assignment.units) == [{1, 1}, {1, 2}]
    end
  end

  describe "solve/3 — offer-only options (cour candidates)" do
    # A cour candidate's scope is classified contextually and its naming
    # is fuzzy, so it is never auto-grabbed: `offer_only` forces it into
    # the offers bucket regardless of fit. The user confirms on the board.

    test "an offer-only pack is never assigned — it only ever surfaces as an offer" do
      wanted = [{1, 29}, {1, 30}]

      # No fit gating active (no span_sizes); without offer_only this pack
      # would consolidate and auto-grab both units.
      options = [option("cour2", {:episodes, 1, 29, 30}, offer_only: true)]

      solution = Planner.solve(wanted, options, prefs(wanted))

      assert solution.assignments == []
      assert Enum.sort(solution.unfound) == [{1, 29}, {1, 30}]
      assert solution.offers[{1, 29}].result.guid == "cour2"
      assert solution.offers[{1, 30}].result.guid == "cour2"
    end

    test "a real single is assigned while the offer-only pack stays an offer" do
      wanted = [{1, 29}]

      options = [
        option("cour2", {:episodes, 1, 29, 38}, offer_only: true, seeders: 900),
        option("e29", {:episode, 1, 29}, seeders: 5)
      ]

      solution = Planner.solve(wanted, options, prefs(wanted))

      assert assigned_guid_for(solution, {1, 29}) == "e29"
      assert solution.unfound == []
    end
  end

  describe "solve/3 — below-floor counts" do
    test "unfound units carry the count of identity-verified options below the floor" do
      wanted = [{1, 1}, {1, 2}, {1, 3}]

      options = [
        option("sd-e1-a", {:episode, 1, 1}, quality: nil),
        option("sd-e1-b", {:episode, 1, 1}, quality: nil),
        option("good-e2", {:episode, 1, 2}, quality: :hd_1080p),
        option("sd-e2", {:episode, 1, 2}, quality: nil)
      ]

      solution = Planner.solve(wanted, options, prefs(wanted))

      # {1, 2} is assigned, so it never carries a count; {1, 3} has no
      # coverage at all — a bare unfound stores nothing.
      assert solution.below_floor == %{{1, 1} => 2}
    end

    test "a below-floor pack counts only for units it can physically cover" do
      wanted = [{1, 1}, {1, 2}]

      options = [
        option("sd-pack", {:season, 1}, quality: nil, coverable: MapSet.new([{1, 1}]))
      ]

      solution = Planner.solve(wanted, options, prefs(wanted))

      assert solution.below_floor == %{{1, 1} => 1}
    end
  end
end
