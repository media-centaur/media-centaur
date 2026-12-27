defmodule MediaCentaur.Playback.EpisodeRangeTest do
  @moduledoc """
  Playback of a playable item that covers an episode range (ADR-087): a
  two-episode item on episodes 6 and 7 of a season, with episode 8 after
  it. The entry names the range, whichever covered episode was asked for,
  and the successor is the item after the range's last episode.
  """
  use MediaCentaur.DataCase, async: false

  import MediaCentaur.TestFactory

  alias MediaCentaur.Library.Episode
  alias MediaCentaur.Playback.{Entry, NextEpisode, Resolver}
  alias MediaCentaur.Repo

  setup do
    dir = Path.join(System.tmp_dir!(), "episode-range-test-#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    on_exit(fn -> File.rm_rf!(dir) end)

    series = create_tv_series(%{name: "Sample Show"})

    season =
      create_season(%{
        tv_series_id: series.id,
        season_number: 6,
        episode_list: [
          %{episode_number: 6, name: "The Story (1)"},
          %{episode_number: 7, name: "The Story (2)"}
        ]
      })

    sixth = create_episode(%{season_id: season.id, episode_number: 6, name: "The Story (1)"})
    range_path = media_file!(dir, "Sample.Show.S06E06-E07.mkv")
    item = create_range_item(sixth, 2)
    create_linked_file(%{playable_item_id: item.id, file_path: range_path, media_dir: dir})

    eighth =
      create_episode(%{
        season_id: season.id,
        episode_number: 8,
        name: "Eight",
        content_url: media_file!(dir, "Sample.Show.S06E08.mkv")
      })

    %{
      series: series,
      sixth: sixth,
      seventh: Repo.get_by!(Episode, season_id: season.id, episode_number: 7),
      eighth: eighth,
      range_path: range_path
    }
  end

  defp media_file!(dir, name) do
    path = Path.join(dir, name)
    File.write!(path, "media")
    path
  end

  test "Play on the series starts the item, named by its range", context do
    assert {:ok, %{entry: entry}} = Resolver.resolve(owner_profile_id(), context.series.id)

    assert %Entry{
             season_number: 6,
             episode_number: 6,
             episode_count: 2,
             episode_name: "The Story (1) / The Story (2)"
           } =
             entry

    assert entry.episode_id == context.sixth.id
    assert entry.content_url == context.range_path
  end

  test "Play on the covered episode starts the same item", context do
    assert {:ok, %{entry: on_first}} = Resolver.resolve(owner_profile_id(), context.sixth.id)
    assert {:ok, %{entry: on_covered}} = Resolver.resolve(owner_profile_id(), context.seventh.id)

    assert on_covered == on_first
    assert on_covered.episode_id == context.sixth.id
    assert on_covered.episode_count == 2
  end

  test "the completed item names both episodes", context do
    {:ok, %{entry: entry}} = Resolver.resolve(owner_profile_id(), context.seventh.id)

    assert Entry.item(entry) == {:episode, context.sixth.id, 6, 6..7}
  end

  test "the successor is the item after the range's last episode", context do
    assert {:ok, entry} = NextEpisode.resolve(owner_profile_id(), context.sixth.id)

    assert entry.episode_id == context.eighth.id
    assert %Entry{season_number: 6, episode_number: 8, episode_count: 1, episode_name: "Eight"} = entry
  end

  test "an advance onto the item's file is identified as the range", context do
    assert {:ok, entry} = NextEpisode.identify(context.series.id, context.range_path)

    assert entry.episode_id == context.sixth.id
    assert entry.episode_count == 2
  end
end
