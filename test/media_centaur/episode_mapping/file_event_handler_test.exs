defmodule MediaCentaur.EpisodeMapping.FileEventHandlerTest do
  @moduledoc """
  The episode-mapping queue's side of "this file is no longer library
  content": a file deleted from disk or retracted by an ignore rule
  (`{:files_removed, paths}` on `Topics.library_file_events()`) has no
  position left to decide. Until 2026-09-29 only the Review queue reacted,
  and a removed file stayed listed at a path that no longer existed.
  """
  use MediaCentaur.DataCase, async: false

  alias MediaCentaur.EpisodeMapping
  alias MediaCentaur.EpisodeMapping.FileEventHandler
  alias MediaCentaur.Topics

  defp divert!(file_path) do
    {:ok, awaiting} =
      EpisodeMapping.divert(%{
        file_path: file_path,
        media_dir: "/media/test",
        tmdb_id: 4242,
        claimed_season: 2,
        claimed_episode: 1
      })

    awaiting
  end

  describe "drop_awaiting_files/1" do
    test "deletes the rows for the given paths, whatever their status, and leaves the rest" do
      gone = divert!("/media/test/gone.mkv")
      {:ok, _} = EpisodeMapping.dismiss_awaiting(divert!("/media/test/dismissed.mkv"))
      kept = divert!("/media/test/stays.mkv")

      assert {:ok, 2} =
               EpisodeMapping.drop_awaiting_files(["/media/test/gone.mkv", "/media/test/dismissed.mkv"])

      ids = Enum.map(EpisodeMapping.list_awaiting(), & &1.id)
      refute gone.id in ids
      assert ids == [kept.id]
    end

    test "reports zero for an empty path list" do
      assert {:ok, 0} = EpisodeMapping.drop_awaiting_files([])
    end
  end

  describe "reacting to {:files_removed, paths}" do
    setup do
      start_supervised!(FileEventHandler)
      :ok
    end

    test "drops the row for a removed file" do
      divert!("/media/test/gone.mkv")
      kept = divert!("/media/test/stays.mkv")

      Topics.publish(Topics.library_file_events(), {:files_removed, ["/media/test/gone.mkv"]})
      :ok = FileEventHandler.__sync_for_test__()

      assert Enum.map(EpisodeMapping.list_awaiting(), & &1.id) == [kept.id]
    end
  end

  describe "reacting to a file that linked or was parked" do
    import MediaCentaur.TestFactory

    setup do
      start_supervised!(FileEventHandler)

      series = create_tv_series(%{name: "Sample Show", tmdb_id: "4242"})
      season = create_season(%{tv_series_id: series.id, season_number: 1, name: "Season 1"})

      {:ok, _season} =
        MediaCentaur.TMDB.Store.record_season_fetched(
          4242,
          1,
          MediaCentaur.TmdbStubs.season_detail(%{
            "season_number" => 1,
            "episodes" => [%{"episode_number" => 1, "name" => "First", "runtime" => 21}]
          }),
          nil
        )

      episode = create_episode(%{season_id: season.id, episode_number: 1, name: "First"})
      path = "/media/test/Sample.Show.S01E01.1080p.WEB-DL.mkv"

      file =
        create_linked_file(%{
          playable_item_id: create_playable_item_for_episode(episode).id,
          file_path: path,
          media_dir: "/media/test"
        })

      %{linked_file: file, path: path}
    end

    test "judges the show's links: a file twice its episode's length is flagged", %{
      linked_file: file,
      path: path
    } do
      describe_file(file, %{duration_seconds: 2700})

      Topics.publish(Topics.library_file_events(), {:file_linked, path})
      :ok = FileEventHandler.__sync_for_test__()

      assert Enum.map(EpisodeMapping.list_awaiting(), & &1.file_path) == [path]
    end

    test "clears the row of a parked file that has now linked and holds up", %{path: path} do
      {:ok, _parked} =
        EpisodeMapping.divert(%{
          file_path: path,
          media_dir: "/media/test",
          tmdb_id: 4242,
          claimed_season: 1,
          claimed_episode: 1
        })

      Topics.publish(Topics.library_file_events(), {:file_linked, path})
      :ok = FileEventHandler.__sync_for_test__()

      assert EpisodeMapping.list_awaiting() == []
    end
  end
end
