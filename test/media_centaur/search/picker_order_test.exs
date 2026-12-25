defmodule MediaCentaur.Search.PickerOrderTest do
  use MediaCentaur.Case, async: true

  alias MediaCentaur.Search.{Assessment, PickerOrder, ReleaseCoverage, SearchResult}

  defp release(title, attrs \\ %{}),
    do: struct(%SearchResult{title: title, guid: title, indexer_id: 1}, attrs)

  defp sorted(candidates, wanted) do
    candidates
    |> Enum.shuffle()
    |> Enum.sort_by(fn {result, reasons} ->
      assessment = %Assessment{reasons: reasons, scope: ReleaseCoverage.classify(result.title, nil)}
      PickerOrder.key(result, assessment, wanted, "fidelity")
    end)
  end

  @season for episode <- 1..3, do: {1, episode}

  test "for a season: the pack, then its episodes by resolution, source and popularity" do
    order = [
      {release("Sample.Show.S01.720p.WEB-DL"), []},
      {release("Sample.Show.S01E01.2160p.WEB-DL"), []},
      {release("Sample.Show.S01E01.1080p.BluRay.REMUX"), []},
      {release("Sample.Show.S01E01.1080p.WEB-DL", %{grabs: 90}), []},
      {release("Sample.Show.S01E01.1080p.WEB-DL.x264", %{seeders: 4}), []},
      {release("Sample.Show.S01E01.720p.WEB-DL"), []},
      {release("Sample.Show.S01E01"), []}
    ]

    assert sorted(order, @season) == order
  end

  test "of two packs that bring the same, the one that downloads less comes first" do
    order = [{release("Sample.Show.S01.1080p"), []}, {release("Sample.Show.S01-S05.2160p"), []}]

    assert sorted(order, @season) == order
  end

  test "for one episode: the single, then the pack" do
    order = [{release("Sample.Show.S01E01.1080p"), []}, {release("Sample.Show.S01.2160p"), []}]

    assert sorted(order, [{1, 1}]) == order
  end

  test "a flagged release comes last, whatever it brings" do
    order = [
      {release("Sample.Show.S01E01.720p"), []},
      {release("Sample.Show.S01E01.2160p"), [:numbering]},
      {release("Sample.Show.S01.2160p"), [:red_flag]}
    ]

    assert sorted(order, @season) == order
  end
end
