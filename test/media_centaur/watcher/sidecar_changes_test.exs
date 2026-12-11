defmodule MediaCentaur.Watcher.SidecarChangesTest do
  # async: false — a real Watcher registers in the application-wide registry
  # and its work writes to the database, so the sandbox must be shared.
  use MediaCentaur.DataCase, async: false

  import MediaCentaur.Eventually
  import MediaCentaur.TaskAwaits

  alias MediaCentaur.Subtitles
  alias MediaCentaur.Watcher

  setup do
    media_dir = Path.join(System.tmp_dir!(), "watcher_sidecars_#{System.unique_integer([:positive])}")
    video_path = Path.join(media_dir, "Sample Movie/Sample.Movie.2020.mkv")
    File.mkdir_p!(Path.dirname(video_path))
    File.write!(video_path, "")
    on_exit(fn -> File.rm_rf!(media_dir) end)

    linked_file =
      create_linked_file(%{
        movie_id: create_standalone_movie().id,
        file_path: video_path,
        media_dir: media_dir
      })

    %{media_dir: media_dir, video_path: video_path, linked_file: linked_file}
  end

  defp sidecar_languages(linked_file),
    do: linked_file.id |> Subtitles.list_tracks_for_file() |> Enum.map(& &1.language)

  defp start_watching(media_dir) do
    pid = start_supervised!({Watcher, media_dir})
    assert eventually(fn -> Watcher.status(pid) == :watching end)
    pid
  end

  test "a sidecar that arrived while nothing was watching is recorded by the scan", %{
    media_dir: media_dir,
    video_path: video_path,
    linked_file: linked_file
  } do
    File.write!(Path.rootname(video_path) <> ".en.srt", "")

    pid = start_watching(media_dir)
    assert {:ok, _new_files} = Watcher.scan(pid)

    assert sidecar_languages(linked_file) == ["en"]
  end

  test "a sidecar written beside a linked file is recorded, and leaves the records when deleted", %{
    media_dir: media_dir,
    video_path: video_path,
    linked_file: linked_file
  } do
    pid = start_watching(media_dir)
    assert {:ok, _new_files} = Watcher.scan(pid)
    assert sidecar_languages(linked_file) == []

    sidecar_path = Path.rootname(video_path) <> ".en.srt"

    # `:watching` says the backend started, not that inotifywait has its
    # watches in place, so the write is repeated until one is seen. The
    # interval is longer than the watcher's quiet period.
    assert eventually(
             fn ->
               File.write!(sidecar_path, "")
               sidecar_languages(linked_file) == ["en"]
             end,
             timeout: 10_000,
             interval: 1_500
           )

    File.rm!(sidecar_path)
    assert eventually(fn -> sidecar_languages(linked_file) == [] end, timeout: 5_000)

    await_supervised_tasks()
  end
end
