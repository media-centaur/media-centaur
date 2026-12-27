defmodule MediaCentaur.Acquisition.PickListTest do
  use MediaCentaur.Case, async: true

  alias MediaCentaur.Acquisition.PickList
  alias MediaCentaur.Search.{Criteria, SearchResult}

  @episode %Criteria{
    type: :tmdb,
    title: "Sample Show",
    tmdb_type: :tv,
    season_number: 1,
    episode_number: 4
  }

  defp release(guid, attrs \\ %{}) do
    struct!(
      %SearchResult{
        title: "Sample.Show.S01E04.1080p.WEB-DL-#{guid}",
        guid: guid,
        indexer_id: 1,
        seeders: 20,
        size_bytes: 2_000_000_000
      },
      attrs
    )
  end

  defp build(results, sets \\ []) do
    PickList.build(results, @episode, [{1, 4}],
      failed_before: MapSet.new(Keyword.get(sets, :failed_before, [])),
      hidden: MapSet.new(Keyword.get(sets, :hidden, [])),
      size_preference: "fidelity"
    )
  end

  defp guids(%{offered: offered}), do: Enum.map(offered, & &1.result.guid)

  test "lists the title's releases that have the episode, the better first" do
    results = [release("few", %{seeders: 2}), release("many", %{seeders: 90})]

    assert guids(build(results)) == ["many", "few"]
  end

  test "a release that failed before is listed last and marked, however good" do
    results = [release("failed", %{seeders: 900}), release("fresh", %{seeders: 5})]

    assert %{offered: [fresh, failed]} = build(results, failed_before: ["failed"])
    assert {fresh.result.guid, fresh.failed_before?} == {"fresh", false}
    assert {failed.result.guid, failed.failed_before?} == {"failed", true}
  end

  test "a release flagged as bait is listed after the clean ones, before those that failed" do
    bait = release("bait", %{title: "Sample.Show.S01E04.1080p.WEB-DL.exe", seeders: 900})
    results = [release("failed", %{seeders: 900}), bait, release("clean")]

    list = build(results, failed_before: ["failed"])

    assert guids(list) == ["clean", "bait", "failed"]
    assert :red_flag in Enum.at(list.offered, 1).assessment.reasons
  end

  test "a hidden release is neither listed nor counted" do
    list = build([release("in-hand"), release("other")], hidden: ["in-hand"])

    assert guids(list) == ["other"]
    assert list.left_out == []
  end

  test "what the gates refuse is left out and counted by reason" do
    other_title = release("other-title", %{title: "Another.Show.S01E04.1080p.WEB-DL"})
    other_episode = release("other-episode", %{title: "Sample.Show.S01E09.1080p.WEB-DL"})

    list = build([release("good"), other_title, other_episode])

    assert guids(list) == ["good"]
    assert Enum.sort(list.left_out) == [coverage: 1, identity: 1]
  end

  test "is no longer than twelve releases" do
    results = for number <- 1..20, do: release("r#{number}", %{seeders: number})

    assert length(build(results).offered) == 12
  end

  test "a typed query's results are not judged: all are listed, those that failed last" do
    results = [release("tried"), release("anything", %{title: "Whatever.The.Person.Typed"})]

    list =
      PickList.build(results, nil, [],
        failed_before: MapSet.new(["tried"]),
        hidden: MapSet.new(),
        size_preference: "fidelity"
      )

    assert guids(list) == ["anything", "tried"]
    assert list.left_out == []
  end
end
