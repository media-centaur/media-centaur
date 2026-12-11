defmodule MediaCentaur.Library.SidecarsTest do
  use MediaCentaur.DataCase, async: false

  alias MediaCentaur.Library.Sidecars
  alias MediaCentaur.Subtitles

  setup do
    media_dir = Path.join(System.tmp_dir!(), "library_sidecars_#{System.unique_integer([:positive])}")
    on_exit(fn -> File.rm_rf!(media_dir) end)

    MediaCentaur.Topics.subscribe(MediaCentaur.Topics.library_updates())

    %{media_dir: media_dir}
  end

  defp linked_movie(media_dir, relative_path) do
    video_path = Path.join(media_dir, relative_path)
    File.mkdir_p!(Path.dirname(video_path))
    File.write!(video_path, "")

    movie = create_standalone_movie()
    file = create_linked_file(%{movie_id: movie.id, file_path: video_path, media_dir: media_dir})
    %{movie: movie, file: file, video_path: video_path}
  end

  defp write_sidecar(video_path, suffix) do
    sidecar_path = Path.rootname(video_path) <> suffix
    File.write!(sidecar_path, "")
    sidecar_path
  end

  defp sidecar_languages(file),
    do: file.id |> Subtitles.list_tracks_for_file() |> Enum.map(& &1.language)

  describe "refresh_directories/1" do
    test "records the new sidecar of a linked file in the directory and announces its title", %{
      media_dir: media_dir
    } do
      changed = linked_movie(media_dir, "Sample Movie A/Sample.Movie.A.mkv")
      elsewhere = linked_movie(media_dir, "Sample Movie B/Sample.Movie.B.mkv")
      write_sidecar(changed.video_path, ".en.srt")
      write_sidecar(elsewhere.video_path, ".en.srt")

      Sidecars.refresh_directories([Path.dirname(changed.video_path)])

      assert sidecar_languages(changed.file) == ["en"]
      assert sidecar_languages(elsewhere.file) == []

      changed_id = changed.movie.id
      assert_receive {:entities_changed, %{entity_ids: [^changed_id]}}, 1_000
    end

    test "announces nothing when the records already match", %{media_dir: media_dir} do
      unchanged = linked_movie(media_dir, "Sample Movie A/Sample.Movie.A.mkv")

      Sidecars.refresh_directories([Path.dirname(unchanged.video_path)])

      refute_receive {:entities_changed, _event}, 300
    end
  end

  describe "refresh_media_dir/1" do
    test "reconciles every linked file of the media directory", %{media_dir: media_dir} do
      first = linked_movie(media_dir, "Sample Movie A/Sample.Movie.A.mkv")
      second = linked_movie(media_dir, "Sample Movie B/Sample.Movie.B.mkv")
      write_sidecar(first.video_path, ".en.srt")
      write_sidecar(second.video_path, ".fr.ass")

      Sidecars.refresh_media_dir(media_dir)

      assert sidecar_languages(first.file) == ["en"]
      assert sidecar_languages(second.file) == ["fr"]

      assert_receive {:entities_changed, %{entity_ids: entity_ids}}, 1_000
      assert Enum.sort(entity_ids) == Enum.sort([first.movie.id, second.movie.id])
    end
  end
end
