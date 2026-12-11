defmodule MediaCentaur.SubtitlesTest do
  use MediaCentaur.DataCase, async: false

  alias MediaCentaur.Subtitles
  alias MediaCentaur.Subtitles.Track

  describe "create_track/1" do
    test "persists a track with required attributes" do
      watched_file = create_linked_file(%{movie_id: create_standalone_movie().id})

      assert {:ok, %Track{} = track} =
               Subtitles.create_track(%{
                 watched_file_id: watched_file.id,
                 kind: :embedded,
                 language: "en",
                 source: "stream:2"
               })

      assert track.watched_file_id == watched_file.id
      assert track.kind == :embedded
      assert track.language == "en"
      assert track.source == "stream:2"
    end

    test "permits nil language (for unknown-language sidecars)" do
      watched_file = create_linked_file(%{movie_id: create_standalone_movie().id})

      assert {:ok, track} =
               Subtitles.create_track(%{
                 watched_file_id: watched_file.id,
                 kind: :sidecar,
                 language: nil,
                 source: "/x/Movie.forced.srt"
               })

      assert track.language == nil
    end

    test "rejects missing required fields" do
      assert {:error, changeset} = Subtitles.create_track(%{})

      assert %{
               watched_file_id: ["can't be blank"],
               kind: ["can't be blank"],
               source: ["can't be blank"]
             } = errors_on(changeset)
    end
  end

  describe "list_tracks_for_file/1" do
    test "returns every track linked to the WatchedFile" do
      watched_file = create_linked_file(%{movie_id: create_standalone_movie().id})

      {:ok, first} =
        Subtitles.create_track(%{
          watched_file_id: watched_file.id,
          kind: :embedded,
          language: "en",
          source: "stream:2"
        })

      {:ok, second} =
        Subtitles.create_track(%{
          watched_file_id: watched_file.id,
          kind: :embedded,
          language: "fr",
          source: "stream:3"
        })

      assert Enum.sort_by(Subtitles.list_tracks_for_file(watched_file.id), & &1.source) ==
               Enum.sort_by([first, second], & &1.source)
    end

    test "returns [] when the file has no tracks" do
      watched_file = create_linked_file(%{movie_id: create_standalone_movie().id})
      assert Subtitles.list_tracks_for_file(watched_file.id) == []
    end

    test "scopes to the requested file only" do
      file_a = create_linked_file(%{movie_id: create_standalone_movie().id})
      file_b = create_linked_file(%{movie_id: create_standalone_movie().id})

      {:ok, track} =
        Subtitles.create_track(%{
          watched_file_id: file_a.id,
          kind: :embedded,
          language: "en",
          source: "stream:2"
        })

      assert Subtitles.list_tracks_for_file(file_a.id) == [track]
      assert Subtitles.list_tracks_for_file(file_b.id) == []
    end
  end

  describe "sidecars_for_presence/1 — the sidecar files beside one presence's file" do
    test "the sidecar tracks of the file at that presence, embedded ones left out; nothing for another" do
      watched_file = create_linked_file(%{movie_id: create_standalone_movie().id})
      other_file = create_linked_file(%{movie_id: create_standalone_movie().id})

      {:ok, _embedded} =
        Subtitles.create_track(%{
          watched_file_id: watched_file.id,
          kind: :embedded,
          language: "en",
          source: "stream:2"
        })

      {:ok, sidecar} =
        Subtitles.create_track(%{
          watched_file_id: watched_file.id,
          kind: :sidecar,
          language: "fr",
          source: "/media/test/sample.fr.srt"
        })

      {:ok, _other} =
        Subtitles.create_track(%{
          watched_file_id: other_file.id,
          kind: :sidecar,
          language: nil,
          source: "/media/test/other.srt"
        })

      assert Enum.map(Subtitles.sidecars_for_presence(watched_file.file_presence_id), & &1.id) == [
               sidecar.id
             ]

      assert Subtitles.sidecars_for_presence(Ecto.UUID.generate()) == []
    end
  end

  describe "refresh_sidecars/1 — sidecar records follow the sidecars on disk" do
    setup do
      dir = Path.join(System.tmp_dir!(), "subtitles_refresh_#{System.unique_integer([:positive])}")
      File.mkdir_p!(dir)
      on_exit(fn -> File.rm_rf!(dir) end)

      video_path = Path.join(dir, "Sample.Movie.2020.mkv")
      File.write!(video_path, "")

      watched_file =
        create_linked_file(%{
          movie_id: create_standalone_movie().id,
          file_path: video_path,
          media_dir: dir
        })

      %{dir: dir, watched_file: watched_file}
    end

    test "a sidecar written after import is recorded, embedded records untouched", %{
      dir: dir,
      watched_file: watched_file
    } do
      {:ok, embedded} =
        Subtitles.create_track(%{
          watched_file_id: watched_file.id,
          kind: :embedded,
          language: "zh",
          source: "stream:2"
        })

      sidecar_path = Path.join(dir, "Sample.Movie.2020.en.srt")
      File.write!(sidecar_path, "")

      assert Subtitles.refresh_sidecars([watched_file]) == [watched_file.id]

      tracks = Subtitles.list_tracks_for_file(watched_file.id)

      assert Enum.map(tracks, &{&1.kind, &1.language, &1.source}) == [
               {:embedded, "zh", "stream:2"},
               {:sidecar, "en", sidecar_path}
             ]

      assert hd(tracks).id == embedded.id
    end

    test "a sidecar deleted from disk loses its record", %{dir: dir, watched_file: watched_file} do
      {:ok, _gone} =
        Subtitles.create_track(%{
          watched_file_id: watched_file.id,
          kind: :sidecar,
          language: "en",
          source: Path.join(dir, "Sample.Movie.2020.en.srt")
        })

      assert Subtitles.refresh_sidecars([watched_file]) == [watched_file.id]
      assert Subtitles.list_tracks_for_file(watched_file.id) == []
    end

    test "records that already match are left alone and not reported", %{
      dir: dir,
      watched_file: watched_file
    } do
      File.write!(Path.join(dir, "Sample.Movie.2020.en.srt"), "")
      assert Subtitles.refresh_sidecars([watched_file]) == [watched_file.id]
      [recorded] = Subtitles.list_tracks_for_file(watched_file.id)

      assert Subtitles.refresh_sidecars([watched_file]) == []
      assert [^recorded] = Subtitles.list_tracks_for_file(watched_file.id)
    end

    test "a file whose video is not on disk keeps its records", %{dir: dir} do
      absent =
        create_linked_file(%{
          movie_id: create_standalone_movie().id,
          file_path: Path.join(dir, "Unmounted.Movie.mkv"),
          media_dir: dir
        })

      {:ok, recorded} =
        Subtitles.create_track(%{
          watched_file_id: absent.id,
          kind: :sidecar,
          language: "en",
          source: Path.join(dir, "Unmounted.Movie.en.srt")
        })

      assert Subtitles.refresh_sidecars([absent]) == []
      assert [^recorded] = Subtitles.list_tracks_for_file(absent.id)
    end
  end

  describe "sidecar?/1" do
    test "a path with a subtitle extension, in any case" do
      assert Subtitles.sidecar?("/media/Sample.Movie.en.srt")
      assert Subtitles.sidecar?("/media/Sample.Movie.ASS")
      refute Subtitles.sidecar?("/media/Sample.Movie.mkv")
      refute Subtitles.sidecar?("/media/Sample.Movie.nfo")
    end
  end

  describe "replace_tracks_for_file/2" do
    test "replaces the existing track set atomically" do
      watched_file = create_linked_file(%{movie_id: create_standalone_movie().id})

      {:ok, _initial} =
        Subtitles.create_track(%{
          watched_file_id: watched_file.id,
          kind: :embedded,
          language: "en",
          source: "stream:2"
        })

      assert {:ok, [%Track{language: "fr"}, %Track{language: "es"}]} =
               Subtitles.replace_tracks_for_file(watched_file.id, [
                 %{kind: :embedded, language: "fr", source: "stream:3"},
                 %{kind: :sidecar, language: "es", source: "/x/Movie.es.srt"}
               ])

      languages =
        watched_file.id
        |> Subtitles.list_tracks_for_file()
        |> Enum.map(& &1.language)
        |> Enum.sort()

      assert languages == ["es", "fr"]
    end

    test "passing an empty list clears tracks" do
      watched_file = create_linked_file(%{movie_id: create_standalone_movie().id})

      {:ok, _} =
        Subtitles.create_track(%{
          watched_file_id: watched_file.id,
          kind: :embedded,
          language: "en",
          source: "stream:2"
        })

      assert {:ok, []} = Subtitles.replace_tracks_for_file(watched_file.id, [])
      assert Subtitles.list_tracks_for_file(watched_file.id) == []
    end

    test "accepts %Track{} structs and normalises to the FK" do
      watched_file = create_linked_file(%{movie_id: create_standalone_movie().id})

      tracks_from_detector = [
        %Track{kind: :embedded, language: "en", source: "stream:2"},
        %Track{kind: :sidecar, language: nil, source: "/x/forced.srt"}
      ]

      assert {:ok, [%Track{language: "en"}, %Track{language: nil}]} =
               Subtitles.replace_tracks_for_file(watched_file.id, tracks_from_detector)

      sources =
        watched_file.id
        |> Subtitles.list_tracks_for_file()
        |> Enum.map(& &1.source)
        |> Enum.sort()

      assert sources == ["/x/forced.srt", "stream:2"]
    end
  end

  describe "aggregate_track_languages/1" do
    # The query-free sibling of aggregate_languages_for_files/1 — same
    # display semantics over already-loaded tracks (the detail
    # projection's SubtitleTrack view structs).
    test "dedupes, sorts alphabetically, single trailing nil for unknowns" do
      tracks = [
        %{language: "fr", kind: :embedded},
        %{language: "en", kind: :embedded},
        %{language: "en", kind: :sidecar},
        %{language: nil, kind: :sidecar},
        %{language: nil, kind: :sidecar}
      ]

      assert Subtitles.aggregate_track_languages(tracks) == ["en", "fr", nil]
    end

    test "returns [] for no tracks" do
      assert Subtitles.aggregate_track_languages([]) == []
    end
  end

  describe "aggregate_languages_for_files/1" do
    test "returns [] for an empty file list" do
      assert Subtitles.aggregate_languages_for_files([]) == []
    end

    test "returns [] when files have no tracks" do
      file_a = create_linked_file(%{movie_id: create_standalone_movie().id})
      file_b = create_linked_file(%{movie_id: create_standalone_movie().id})

      assert Subtitles.aggregate_languages_for_files([file_a.id, file_b.id]) == []
    end

    test "extracts and dedupes ISO codes across files" do
      file_a = create_linked_file(%{movie_id: create_standalone_movie().id})
      file_b = create_linked_file(%{movie_id: create_standalone_movie().id})

      {:ok, _} =
        Subtitles.create_track(%{
          watched_file_id: file_a.id,
          kind: :embedded,
          language: "en",
          source: "stream:2"
        })

      {:ok, _} =
        Subtitles.create_track(%{
          watched_file_id: file_a.id,
          kind: :embedded,
          language: "es",
          source: "stream:3"
        })

      {:ok, _} =
        Subtitles.create_track(%{
          watched_file_id: file_b.id,
          kind: :embedded,
          language: "en",
          source: "stream:2"
        })

      {:ok, _} =
        Subtitles.create_track(%{
          watched_file_id: file_b.id,
          kind: :embedded,
          language: "fr",
          source: "stream:4"
        })

      assert Subtitles.aggregate_languages_for_files([file_a.id, file_b.id]) == ["en", "es", "fr"]
    end

    test "sorts known languages alphabetically, with nil last for unknown sidecars" do
      file = create_linked_file(%{movie_id: create_standalone_movie().id})

      {:ok, _} =
        Subtitles.create_track(%{
          watched_file_id: file.id,
          kind: :sidecar,
          language: nil,
          source: "/x/Movie.forced.srt"
        })

      {:ok, _} =
        Subtitles.create_track(%{
          watched_file_id: file.id,
          kind: :embedded,
          language: "fr",
          source: "stream:5"
        })

      {:ok, _} =
        Subtitles.create_track(%{
          watched_file_id: file.id,
          kind: :embedded,
          language: "de",
          source: "stream:3"
        })

      {:ok, _} =
        Subtitles.create_track(%{
          watched_file_id: file.id,
          kind: :embedded,
          language: "en",
          source: "stream:2"
        })

      assert Subtitles.aggregate_languages_for_files([file.id]) == ["de", "en", "fr", nil]
    end

    test "collapses multiple unknown-language sidecars to a single nil" do
      file = create_linked_file(%{movie_id: create_standalone_movie().id})

      {:ok, _} =
        Subtitles.create_track(%{
          watched_file_id: file.id,
          kind: :sidecar,
          language: nil,
          source: "/x/Movie.forced.srt"
        })

      {:ok, _} =
        Subtitles.create_track(%{
          watched_file_id: file.id,
          kind: :sidecar,
          language: nil,
          source: "/x/Movie.sdh.srt"
        })

      assert Subtitles.aggregate_languages_for_files([file.id]) == [nil]
    end

    test "accepts WatchedFile structs and resolves their ids" do
      file = create_linked_file(%{movie_id: create_standalone_movie().id})

      {:ok, _} =
        Subtitles.create_track(%{
          watched_file_id: file.id,
          kind: :embedded,
          language: "en",
          source: "stream:2"
        })

      assert Subtitles.aggregate_languages_for_files([file]) == ["en"]
    end
  end

  describe "list_tracks_for_files/1" do
    test "groups every track by its watched_file_id" do
      file_a = create_linked_file(%{movie_id: create_standalone_movie().id})
      file_b = create_linked_file(%{movie_id: create_standalone_movie().id})

      {:ok, _} =
        Subtitles.create_track(%{
          watched_file_id: file_a.id,
          kind: :embedded,
          language: "en",
          source: "stream:2"
        })

      {:ok, _} =
        Subtitles.create_track(%{
          watched_file_id: file_a.id,
          kind: :sidecar,
          language: "fr",
          source: "/x/a.fr.srt"
        })

      {:ok, _} =
        Subtitles.create_track(%{
          watched_file_id: file_b.id,
          kind: :embedded,
          language: "de",
          source: "stream:3"
        })

      result = Subtitles.list_tracks_for_files([file_a.id, file_b.id])

      assert length(Map.fetch!(result, file_a.id)) == 2
      assert [%Track{language: "de"}] = Map.fetch!(result, file_b.id)
    end

    test "returns an empty map for an empty id list" do
      assert Subtitles.list_tracks_for_files([]) == %{}
    end

    test "omits files that have no tracks" do
      file = create_linked_file(%{movie_id: create_standalone_movie().id})

      assert Subtitles.list_tracks_for_files([file.id]) == %{}
    end
  end
end
