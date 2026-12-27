defmodule MediaCentaurWeb.LibraryHelpersTest do
  use MediaCentaur.Case, async: true

  import MediaCentaur.TestFactory

  alias MediaCentaur.Library.TitleProgress
  alias MediaCentaur.Library.Views.BrowseItem
  alias MediaCentaurWeb.LibraryFormatters
  alias MediaCentaurWeb.LibraryHelpers

  # --- Helpers ---

  defp item(overrides) do
    defaults = %{
      id: Map.get(overrides, :id, "id-#{System.unique_integer([:positive])}"),
      kind: Map.get(overrides, :kind, :movie),
      name: Map.get(overrides, :name, "Sample"),
      date_published: Map.get(overrides, :date_published),
      year: Map.get(overrides, :year),
      poster_url: Map.get(overrides, :poster_url),
      rank: Map.get(overrides, :rank)
    }

    struct!(BrowseItem, defaults)
  end

  # --- filtered_by_tab/2 ---

  describe "filtered_by_tab/2" do
    test "returns all entries for :all" do
      entries = [item(%{kind: :movie}), item(%{kind: :tv_series})]
      assert LibraryHelpers.filtered_by_tab(entries, :all) == entries
    end

    test "filters to movies / movie_series / video_object for :movies" do
      movie = item(%{id: "a", kind: :movie, name: "A"})
      series = item(%{id: "b", kind: :movie_series, name: "B"})
      video = item(%{id: "c", kind: :video_object, name: "C"})
      tv = item(%{id: "d", kind: :tv_series, name: "D"})

      result = LibraryHelpers.filtered_by_tab([movie, series, video, tv], :movies)
      assert Enum.map(result, & &1.name) == ["A", "B", "C"]
    end

    test "filters to tv_series for :tv" do
      movie = item(%{kind: :movie, name: "A"})
      tv = item(%{kind: :tv_series, name: "B"})

      result = LibraryHelpers.filtered_by_tab([movie, tv], :tv)
      assert length(result) == 1
      assert hd(result).name == "B"
    end
  end

  # --- filtered_by_text/2 ---

  describe "filtered_by_text/2" do
    test "returns all entries for empty string" do
      entries = [item(%{name: "Anything"})]
      assert LibraryHelpers.filtered_by_text(entries, "") == entries
    end

    test "matches BrowseItem.name case-insensitively" do
      match = item(%{name: "Sample Show"})
      miss = item(%{name: "Other Show"})

      result = LibraryHelpers.filtered_by_text([match, miss], "sample")
      assert length(result) == 1
      assert hd(result).name == "Sample Show"
    end

    test "returns empty list when nothing matches" do
      entries = [item(%{name: "Sample Show"})]
      assert LibraryHelpers.filtered_by_text(entries, "nonexistent") == []
    end
  end

  # --- sorted_by/2 ---

  describe "sorted_by/2" do
    test "sorts alphabetically by name" do
      entries = [
        item(%{name: "Zebra"}),
        item(%{name: "Apple"}),
        item(%{name: "Mango"})
      ]

      result = LibraryHelpers.sorted_by(entries, :alpha)
      assert Enum.map(result, & &1.name) == ["Apple", "Mango", "Zebra"]
    end

    test "sorts by date_published descending for :year" do
      entries = [
        item(%{name: "2020", date_published: ~D[2020-01-01]}),
        item(%{name: "2023", date_published: ~D[2023-05-15]}),
        item(%{name: "2018", date_published: ~D[2018-12-25]})
      ]

      result = LibraryHelpers.sorted_by(entries, :year)
      assert Enum.map(result, & &1.name) == ["2023", "2020", "2018"]
    end

    test "returns entries in input order for :recent (Browse projection is pre-ordered)" do
      a = item(%{name: "Newest", rank: 0})
      b = item(%{name: "Middle", rank: 1})
      c = item(%{name: "Oldest", rank: 2})

      # `:recent` is the projection's implicit order; the helper is a no-op.
      assert LibraryHelpers.sorted_by([a, b, c], :recent) == [a, b, c]
    end

    test "sorts by last played descending for :watched; entries without progress go last" do
      a = item(%{id: "a", name: "Mid"})
      b = item(%{id: "b", name: "Newest"})
      c = item(%{id: "c", name: "No-progress"})

      last_played_by_id = %{"a" => ~U[2026-01-15 00:00:00Z], "b" => ~U[2026-02-01 00:00:00Z]}

      result = LibraryHelpers.sorted_by([a, b, c], :watched, last_played_by_id)
      assert Enum.map(result, & &1.name) == ["Newest", "Mid", "No-progress"]
    end
  end

  # --- sorted_by_last_played/2 ---

  describe "sorted_by_last_played/2" do
    test "sorts by last played descending; entries never played go last" do
      a = item(%{id: "a", name: "Mid"})
      b = item(%{id: "b", name: "Newest"})
      c = item(%{id: "c", name: "No-progress"})

      last_played_by_id = %{"a" => ~U[2026-01-15 00:00:00Z], "b" => ~U[2026-02-01 00:00:00Z]}

      result = LibraryHelpers.sorted_by_last_played([a, b, c], last_played_by_id)
      assert Enum.map(result, & &1.name) == ["Newest", "Mid", "No-progress"]
    end
  end

  # --- put_title_progress/3 ---

  describe "put_title_progress/3" do
    test "a title in progress or complete takes the progress the event carries" do
      in_progress = %TitleProgress{state: :in_progress, before_next: 1, total: 3}
      complete = %TitleProgress{state: :complete, before_next: 3, total: 3}

      assert LibraryHelpers.put_title_progress(%{"a" => complete}, "a", in_progress) ==
               %{"a" => in_progress}

      assert LibraryHelpers.put_title_progress(%{}, "a", complete) == %{"a" => complete}
    end

    test "an unstarted title is absent, as it is from the bulk read" do
      unstarted = %TitleProgress{state: :unstarted, before_next: 0, total: 3}
      in_progress = %TitleProgress{state: :in_progress, before_next: 1, total: 3}

      assert LibraryHelpers.put_title_progress(%{"a" => in_progress, "b" => in_progress}, "a", unstarted) ==
               %{"b" => in_progress}
    end
  end

  # --- last_played_after/3 ---

  describe "last_played_after/3" do
    test "the changed record's time becomes the title's last played" do
      record = build_progress(%{last_watched_at: ~U[2026-03-01 20:00:00Z]})

      assert LibraryHelpers.last_played_after(%{"a" => ~U[2026-01-15 00:00:00Z]}, "a", record) ==
               {:ok, %{"a" => ~U[2026-03-01 20:00:00Z]}}

      assert LibraryHelpers.last_played_after(%{}, "a", record) ==
               {:ok, %{"a" => ~U[2026-03-01 20:00:00Z]}}
    end

    test "a record older than the title's last played leaves it alone" do
      last_played_by_id = %{"a" => ~U[2026-03-01 20:00:00Z]}
      record = build_progress(%{last_watched_at: ~U[2026-01-15 00:00:00Z]})

      assert LibraryHelpers.last_played_after(last_played_by_id, "a", record) == {:ok, last_played_by_id}
    end

    test "a record with no time, a hand mark, changes nothing" do
      record = build_progress(%{last_watched_at: nil, completed: true})

      assert LibraryHelpers.last_played_after(%{}, "a", record) == {:ok, %{}}
    end

    test "an event that names no record cannot say, so the title is read again" do
      assert LibraryHelpers.last_played_after(%{"a" => ~U[2026-03-01 20:00:00Z]}, "a", nil) == :reread
    end
  end

  # --- ids_by_kind/1 ---

  describe "ids_by_kind/1" do
    test "groups the entries' ids by container kind" do
      entries = [
        item(%{id: "a", kind: :movie}),
        item(%{id: "b", kind: :tv_series}),
        item(%{id: "c", kind: :movie})
      ]

      assert LibraryHelpers.ids_by_kind(entries) == %{movie: ["a", "c"], tv_series: ["b"]}
    end
  end

  # --- tab_counts/1 ---

  describe "tab_counts/1" do
    test "counts entries by kind bucket" do
      entries = [
        item(%{kind: :movie}),
        item(%{kind: :movie}),
        item(%{kind: :tv_series}),
        item(%{kind: :movie_series}),
        item(%{kind: :video_object})
      ]

      assert LibraryHelpers.tab_counts(entries) == %{all: 5, movies: 4, tv: 1}
    end

    test "returns zeros for empty list" do
      assert LibraryHelpers.tab_counts([]) == %{all: 0, movies: 0, tv: 0}
    end
  end

  # --- format_human_duration/1 ---

  describe "format_human_duration/1" do
    test "formats hours and minutes" do
      assert LibraryFormatters.format_human_duration(5400) == "1h 30m"
    end

    test "formats hours only when no remaining minutes" do
      assert LibraryFormatters.format_human_duration(7200) == "2h"
    end

    test "formats minutes only" do
      assert LibraryFormatters.format_human_duration(300) == "5m"
    end

    test "returns under 1 minute for small values" do
      assert LibraryFormatters.format_human_duration(30) == "< 1m"
    end
  end

  # --- format_type/1 ---

  describe "format_type/1" do
    test "formats known types" do
      assert LibraryFormatters.format_type(:movie) == "Movie"
      assert LibraryFormatters.format_type(:movie_series) == "Movie Series"
      assert LibraryFormatters.format_type(:tv_series) == "TV Series"
      assert LibraryFormatters.format_type(:video_object) == "Video"
    end

    test "capitalizes unknown types" do
      assert LibraryFormatters.format_type(:documentary) == "Documentary"
    end
  end

  # --- reload_strategy/1 ---

  describe "reload_strategy/1" do
    test "returns :reset when new_entries is non-empty" do
      assert LibraryHelpers.reload_strategy(%{
               new_entries: [:new_entry_a],
               changed_ids: MapSet.new([:new_entry_a])
             }) == :reset
    end

    test "returns :reset even when deletions are also present" do
      assert LibraryHelpers.reload_strategy(%{
               new_entries: [:new_entry],
               changed_ids: MapSet.new([:new_entry, :deleted_entry])
             }) == :reset
    end

    test "returns {:touch, ids} for pure deletions" do
      assert LibraryHelpers.reload_strategy(%{
               new_entries: [],
               changed_ids: MapSet.new([:deleted_entry])
             }) == {:touch, [:deleted_entry]}
    end

    test "returns {:touch, ids} for in-place updates" do
      assert {:touch, ids} =
               LibraryHelpers.reload_strategy(%{
                 new_entries: [],
                 changed_ids: MapSet.new([:updated_a, :updated_b])
               })

      assert Enum.sort(ids) == [:updated_a, :updated_b]
    end

    test "returns {:touch, []} for an empty change set" do
      assert LibraryHelpers.reload_strategy(%{
               new_entries: [],
               changed_ids: MapSet.new()
             }) == {:touch, []}
    end
  end

  # `resolve_progress_fk/4` retired with the leaf-id addressing
  # convergence (collection-detail-coherence campaign): rows send the
  # leaf container id outright, so nothing maps season/ordinal keys
  # back to containers anymore.

  # --- offline_summary/2 ---

  describe "offline_summary/2" do
    test "returns nil when every dir is :watching" do
      assert LibraryHelpers.offline_summary(%{"/mnt/a" => :watching}, 0) == nil
      assert LibraryHelpers.offline_summary(%{}, 0) == nil
    end

    test "returns nil when dirs are :initializing (not yet unavailable)" do
      assert LibraryHelpers.offline_summary(%{"/mnt/a" => :initializing}, 0) == nil
    end

    test "single-dir offline, pluralises items correctly" do
      status = %{"/mnt/videos" => :unavailable}

      assert LibraryHelpers.offline_summary(status, 1) ==
               "/mnt/videos is offline — 1 item temporarily unavailable."

      assert LibraryHelpers.offline_summary(status, 23) ==
               "/mnt/videos is offline — 23 items temporarily unavailable."
    end

    test "multiple dirs offline mentions the count instead of naming each" do
      status = %{
        "/mnt/videos" => :unavailable,
        "/mnt/nas/media" => :unavailable,
        "/mnt/extra" => :watching
      }

      assert LibraryHelpers.offline_summary(status, 41) ==
               "2 storage locations offline — 41 items temporarily unavailable."
    end

    test "zero items edge case (dir offline but nothing indexed from it yet)" do
      status = %{"/mnt/videos" => :unavailable}

      assert LibraryHelpers.offline_summary(status, 0) ==
               "/mnt/videos is offline — 0 items temporarily unavailable."
    end
  end

  describe "playback_failed_flash/1" do
    test "episode with season and episode numbers includes S0xE0y" do
      payload = %{
        message: "Failed to recognize file format.",
        entity_name: "Sample Show",
        season_number: 3,
        episode_number: 5,
        episode_name: "One Day",
        content_url: "/mnt/tv/Sample Show/Sample.Show.S03E05.mkv"
      }

      assert LibraryFormatters.playback_failed_flash(payload) ==
               "Couldn't play Sample Show S3 E5 — Failed to recognize file format."
    end

    test "movie without season/episode falls back to entity name only" do
      payload = %{
        message: "Error opening input file",
        entity_name: "Sample Movie",
        season_number: nil,
        episode_number: nil,
        episode_name: nil,
        content_url: "/mnt/movies/Sample.Movie.mkv"
      }

      assert LibraryFormatters.playback_failed_flash(payload) ==
               "Couldn't play Sample Movie — Error opening input file."
    end

    test "unknown entity name uses filename" do
      payload = %{
        message: "Cannot open file",
        entity_name: nil,
        season_number: nil,
        episode_number: nil,
        episode_name: nil,
        content_url: "/mnt/tv/Something.S01E01.mkv"
      }

      assert LibraryFormatters.playback_failed_flash(payload) ==
               "Couldn't play Something.S01E01.mkv — Cannot open file."
    end

    test "preserves exclamation mark in terminal punctuation" do
      payload = %{
        message: "Nope!",
        entity_name: "Show",
        season_number: 1,
        episode_number: 2,
        episode_name: nil,
        content_url: "/x.mkv"
      }

      assert LibraryFormatters.playback_failed_flash(payload) ==
               "Couldn't play Show S1 E2 — Nope!"
    end

    test "hints about storage when message looks like a missing-file error" do
      payload = %{
        message: "Error opening input: No such file or directory",
        entity_name: "Show",
        season_number: 2,
        episode_number: 3,
        episode_name: nil,
        content_url: "/mnt/tv/Show.S02E03.mkv"
      }

      flash = LibraryFormatters.playback_failed_flash(payload)

      assert flash =~ "Couldn't play Show S2 E3"
      assert flash =~ "drive is mounted"
    end
  end

  # --- empty_library_reason/1 ---

  describe "empty_library_reason/1" do
    defp library_state(overrides) do
      Map.merge(
        %{media_dirs_configured?: true, tmdb_ready?: true, pipeline_queue_depth: 0},
        Map.new(overrides)
      )
    end

    test "no media directory configured comes first" do
      assert LibraryHelpers.empty_library_reason(library_state(media_dirs_configured?: false)) ==
               :no_media_dirs

      assert LibraryHelpers.empty_library_reason(
               library_state(media_dirs_configured?: false, tmdb_ready?: false, pipeline_queue_depth: 7)
             ) == :no_media_dirs
    end

    test "directories set without a tested TMDB key: files wait for TMDB" do
      assert LibraryHelpers.empty_library_reason(library_state(tmdb_ready?: false)) == :tmdb_not_ready
    end

    test "an import in flight reads as importing" do
      assert LibraryHelpers.empty_library_reason(library_state(pipeline_queue_depth: 7)) == :importing
    end

    test "directories set, TMDB ready and nothing in flight reads as nothing imported" do
      assert LibraryHelpers.empty_library_reason(library_state([])) == :nothing_imported
    end
  end

  # --- empty_grid_reason/2 ---

  describe "empty_grid_reason/2" do
    test "returns :none when the grid has cards to show" do
      assert LibraryHelpers.empty_grid_reason(5, 5) == :none
      assert LibraryHelpers.empty_grid_reason(1, 12) == :none
    end

    test "returns :library_empty when nothing is indexed at all" do
      assert LibraryHelpers.empty_grid_reason(0, 0) == :library_empty
    end

    test "returns :no_matches when the library has entries but filters excluded them all" do
      assert LibraryHelpers.empty_grid_reason(0, 12) == :no_matches
    end
  end

  # --- no_matches_label/1 ---

  describe "no_matches_label/1" do
    test "names the search term when text filtering is active" do
      assert LibraryHelpers.no_matches_label("batman") == "No titles match “batman”."
    end

    test "falls back to a generic message when only non-text filters are active" do
      assert LibraryHelpers.no_matches_label("") == "No titles match your current filters."
    end
  end
end
