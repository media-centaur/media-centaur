defmodule MediaCentaur.Library.PlayingFileTest do
  @moduledoc """
  A playable item with more than one file has one playing file, and every
  surface that names "the file" of a leaf names the same one.
  """
  use MediaCentaur.DataCase, async: false

  alias MediaCentaur.Library
  alias MediaCentaur.Library.Views

  defp episode_with_files(files) do
    tv_series = create_entity(%{type: :tv_series, name: "Sample Show"})
    season = create_season(%{tv_series_id: tv_series.id, season_number: 1})
    episode = create_episode(%{season_id: season.id, episode_number: 1, name: "First"})
    item = create_playable_item_for_episode(episode)

    for {path, description} <- files do
      %{playable_item_id: item.id, file_path: path, media_dir: "/media/tv"}
      |> create_linked_file()
      |> describe_file(description)
    end

    %{tv_series: tv_series, episode: episode, item: item}
  end

  defp stamped_path(episode) do
    {:ok, fetched} = Library.Episodes.fetch(episode.id)
    fetched.content_url
  end

  describe "the playing file" do
    test "is the highest resolution, whichever was linked first" do
      %{episode: episode} =
        episode_with_files([
          {"/media/tv/Sample.Show.S01E01.720p.mkv", %{height: 720, size: 900}},
          {"/media/tv/Sample.Show.S01E01.1080p.mkv", %{height: 1080, size: 500}}
        ])

      assert stamped_path(episode) == "/media/tv/Sample.Show.S01E01.1080p.mkv"

      assert Library.Files.playing_file_path(:episode, episode.id) ==
               "/media/tv/Sample.Show.S01E01.1080p.mkv"
    end

    test "is the larger file when the resolution is the same" do
      %{episode: episode} =
        episode_with_files([
          {"/media/tv/Sample.Show.S01E01.small.mkv", %{height: 1080, size: 500}},
          {"/media/tv/Sample.Show.S01E01.large.mkv", %{height: 1080, size: 900}}
        ])

      assert stamped_path(episode) == "/media/tv/Sample.Show.S01E01.large.mkv"
    end

    test "is a probed file before one with no probe result" do
      %{episode: episode} =
        episode_with_files([
          {"/media/tv/Sample.Show.S01E01.unprobed.mkv", %{}},
          {"/media/tv/Sample.Show.S01E01.probed.mkv", %{height: 480}}
        ])

      assert stamped_path(episode) == "/media/tv/Sample.Show.S01E01.probed.mkv"
    end

    test "is the earliest linked when nothing else tells two files apart" do
      %{episode: episode} =
        episode_with_files([
          {"/media/tv/Sample.Show.S01E01.first.mkv", %{}},
          {"/media/tv/Sample.Show.S01E01.second.mkv", %{}}
        ])

      assert stamped_path(episode) == "/media/tv/Sample.Show.S01E01.first.mkv"
    end

    test "is the file the series fetch and the detail view both name" do
      %{tv_series: tv_series, episode: episode} =
        episode_with_files([
          {"/media/tv/Sample.Show.S01E01.720p.mkv", %{height: 720}},
          {"/media/tv/Sample.Show.S01E01.1080p.mkv", %{height: 1080}}
        ])

      {:ok, series} = Library.Containers.fetch_with_associations(:tv_series, tv_series.id)
      [season] = series.seasons
      [fetched] = season.episodes
      assert fetched.id == episode.id
      assert fetched.content_url == "/media/tv/Sample.Show.S01E01.1080p.mkv"

      detail = Views.Detail.read_by_container(:tv_series, tv_series.id)
      [detail_season] = detail.seasons
      [detail_episode] = detail_season.episodes
      assert detail_episode.content_url == "/media/tv/Sample.Show.S01E01.1080p.mkv"
    end
  end

  describe "the detail view's subtitle tracks" do
    test "are the playing file's, not every file's" do
      %{item: item} =
        episode_with_files([
          {"/media/tv/Sample.Show.S01E01.720p.mkv", %{height: 720}},
          {"/media/tv/Sample.Show.S01E01.1080p.mkv", %{height: 1080}}
        ])

      [lower, higher] =
        Enum.sort_by(
          Library.Files.list_by_paths([
            "/media/tv/Sample.Show.S01E01.720p.mkv",
            "/media/tv/Sample.Show.S01E01.1080p.mkv"
          ]),
          & &1.file_path,
          :desc
        )

      {:ok, _} =
        MediaCentaur.Subtitles.replace_tracks_for_file(lower.id, [
          %{kind: :embedded, language: "de", source: "stream:2"}
        ])

      {:ok, _} =
        MediaCentaur.Subtitles.replace_tracks_for_file(higher.id, [
          %{kind: :embedded, language: "en", source: "stream:2"}
        ])

      assert [%{language: "en"}] = Views.Detail.read(item.id).subtitle_tracks
    end
  end

  describe "fetch_leaf_for_path/1" do
    test "names the leaf of every file of an item, not only the playing one" do
      %{episode: episode} =
        episode_with_files([
          {"/media/tv/Sample.Show.S01E01.720p.mkv", %{height: 720}},
          {"/media/tv/Sample.Show.S01E01.1080p.mkv", %{height: 1080}}
        ])

      assert Library.Files.fetch_leaf_for_path("/media/tv/Sample.Show.S01E01.720p.mkv") ==
               {:ok, {:episode, episode.id}}

      assert Library.Files.fetch_leaf_for_path("/media/tv/Sample.Show.S01E01.1080p.mkv") ==
               {:ok, {:episode, episode.id}}
    end

    test "is not found for a path the library does not know" do
      assert Library.Files.fetch_leaf_for_path("/media/tv/unknown.mkv") == {:error, :not_found}
    end
  end
end
