defmodule MediaCentaurWeb.Components.Title.LogicTest do
  use MediaCentaur.Case, async: true

  import MediaCentaur.SocialRows, only: [person: 1, own_person: 0]
  import MediaCentaur.TestFactory, only: [build_activity: 1, build_entity: 1]

  alias MediaCentaur.TMDB.ReleaseWindow
  alias MediaCentaur.TMDB.Title
  alias MediaCentaurWeb.Components.Title.Detail, as: TitleDetail
  alias MediaCentaurWeb.Components.Title.Logic
  alias MediaCentaurWeb.Components.Title.ModalState
  alias MediaCentaurWeb.ViewModel.LeafDetail

  defp movie(overrides \\ %{}) do
    Title.new!(
      Map.merge(
        %{
          tmdb_id: 777,
          media_type: :movie,
          name: "Sample Movie",
          year: "2010",
          release_date: ~D[2010-03-05]
        },
        overrides
      )
    )
  end

  defp facts(overrides \\ %{}) do
    Map.merge(
      %{rung: nil, acquisition_state: nil, release_mode_available: true},
      overrides
    )
  end

  describe "title_detail/2 tracking facts" do
    test "carries the release window (nil until the preview lands)" do
      detail = Logic.title_detail(movie(), facts())
      assert detail.release_window == nil

      window = %ReleaseWindow{stage: :theatrical}
      detail = Logic.title_detail(movie(), facts(%{release_window: window}))
      assert detail.release_window == window
    end
  end

  describe "title_detail/2 facts" do
    test "carries the title's rung, Off included" do
      assert Logic.title_detail(movie(), facts(%{rung: :list})).rung == :list
      assert Logic.title_detail(movie(), facts()).rung == nil
    end

    test "carries the acquisition state and the indexer's readiness as facts — the action is derived where it mounts" do
      detail =
        Logic.title_detail(
          movie(),
          facts(%{acquisition_state: :downloading, release_mode_available: false})
        )

      assert detail.acquisition_state == :downloading
      refute detail.release_mode_available
      refute Map.has_key?(detail, :primary)
    end

    test "carries the library half when the library owns the title, nil when it does not" do
      entity = %{type: :movie, id: "mv-uuid", name: "Sample Movie"}

      library = %TitleDetail.Library{
        entry: %LeafDetail{entity: entity, progress_records: [], title_progress: nil},
        subject: entity,
        member: nil,
        files: :loading,
        available: true
      }

      assert Logic.title_detail(movie(), facts(%{library: library})).library == library
      assert Logic.title_detail(movie(), facts()).library == nil
    end

    test "carries the activity it speaks for as one row, and the intent's note beside it" do
      row = %{activity: build_activity(%{text: "Watch it."}), author: person("Sample Friend")}

      detail = Logic.title_detail(movie(), facts(%{activity: row, intent_note: "Mine."}))
      assert detail.activity == row
      assert detail.intent_note == "Mine."

      bare = Logic.title_detail(movie(), facts())
      assert bare.activity == nil
      assert bare.intent_note == nil
    end
  end

  describe "snapshot_from_entity/1 — the owner's entity as the title's snapshot" do
    test "a movie: name, year, release date and overview from the entity" do
      entity =
        build_entity(%{
          type: :movie,
          tmdb_id: "603",
          name: "Sample Movie",
          date_published: ~D[1999-03-31],
          description: "A sample overview."
        })

      assert %Title{
               tmdb_id: 603,
               media_type: :movie,
               name: "Sample Movie",
               year: "1999",
               release_date: ~D[1999-03-31],
               overview: "A sample overview.",
               poster_path: nil,
               backdrop_path: nil
             } = Logic.snapshot_from_entity(entity)
    end

    test "a series" do
      entity =
        build_entity(%{
          type: :tv_series,
          tmdb_id: "1399",
          name: "Sample Show",
          date_published: ~D[2011-04-17]
        })

      assert %Title{tmdb_id: 1399, media_type: :tv_series, name: "Sample Show", year: "2011"} =
               Logic.snapshot_from_entity(entity)
    end

    test "a collection member — the projection's integer id, no date" do
      subject = %{type: :movie, tmdb_id: 604, name: "Part 2", date_published: nil, description: nil}

      assert %Title{tmdb_id: 604, media_type: :movie, name: "Part 2", year: nil, release_date: nil} =
               Logic.snapshot_from_entity(subject)
    end

    test "a collection, or an entity without a TMDB identity, has no snapshot" do
      assert Logic.snapshot_from_entity(build_entity(%{type: :movie_series, tmdb_id: "10"})) == nil
      assert Logic.snapshot_from_entity(build_entity(%{type: :movie, tmdb_id: nil})) == nil
    end
  end

  describe "acquisition_marker/1" do
    test "words for each state, nil for none" do
      assert Logic.acquisition_marker(:planning) == "Planning"
      assert Logic.acquisition_marker(:downloading) == "Downloading"
      assert Logic.acquisition_marker(:needs_review) == "Needs review"
      assert Logic.acquisition_marker(nil) == nil
    end
  end

  describe "row_markers/1" do
    test "in library wins, then the acquisition state" do
      assert Logic.row_markers(%{
               media_type: :movie,
               in_library?: true,
               acquisition_state: :downloading,
               rung: :list
             }) == ["In library"]

      assert Logic.row_markers(%{
               media_type: :movie,
               in_library?: false,
               acquisition_state: :needs_review,
               rung: :list
             }) == ["Needs review", "On your list"]

      assert Logic.row_markers(%{
               media_type: :movie,
               in_library?: false,
               acquisition_state: nil,
               rung: nil
             }) == []
    end

    test "an owned series you follow leads with what is happening to it, In library after" do
      owned = %{media_type: :tv_series, in_library?: true, acquisition_state: nil}

      assert Logic.row_markers(Map.put(owned, :rung, :grab)) == ["Auto-grab", "In library"]
      assert Logic.row_markers(Map.put(owned, :rung, :follow)) == ["Tracking", "In library"]

      assert %{owned | acquisition_state: :downloading} |> Map.put(:rung, :grab) |> Logic.row_markers() ==
               ["Downloading", "Auto-grab", "In library"]

      # Not followed, the library's claim is the whole story.
      assert Logic.row_markers(Map.put(owned, :rung, :list)) == ["In library"]
      assert Logic.row_markers(Map.put(owned, :rung, nil)) == ["In library"]
    end
  end

  describe "row_markers/1 tracking" do
    test "a followed title says Tracking, a grabbing one Auto-grab; Off and an owned film say nothing" do
      base = %{media_type: :movie, in_library?: false, acquisition_state: nil, rung: nil}

      assert Logic.row_markers(%{base | rung: :follow}) == ["Tracking"]
      assert Logic.row_markers(%{base | rung: :grab}) == ["Auto-grab"]
      assert Logic.row_markers(%{base | rung: :list}) == ["On your list"]
      assert Logic.row_markers(base) == []
      assert Logic.row_markers(%{base | in_library?: true, rung: :grab}) == ["In library"]
    end

    test "an ignored title carries no marker — Ignored is a Feed stance, not an acquisition state" do
      base = %{media_type: :movie, in_library?: false, acquisition_state: nil}
      assert Logic.row_markers(Map.put(base, :rung, :ignored)) == []
    end
  end

  describe "rung_word/1 — the one vocabulary for a rung as a state" do
    test "names every rung; Off is nothing" do
      assert Logic.rung_word(:list) == "On your list"
      assert Logic.rung_word(:follow) == "Tracking"
      assert Logic.rung_word(:grab) == "Auto-grab"
      assert Logic.rung_word(:ignored) == "Ignored"
      assert Logic.rung_word(nil) == nil
    end
  end

  describe "release_ahead?/2 — whether the Track release dates row has anything to track" do
    test "a series has a release ahead until its TMDB record is settled" do
      show = Title.new!(%{tmdb_id: 2, media_type: :tv_series, name: "Sample Show"})
      assert Logic.release_ahead?(detail(show, nil), ~D[2026-09-14])
      refute Logic.release_ahead?(detail(show, nil, true), ~D[2026-09-14])
    end

    test "without the window, the snapshot's primary date decides" do
      assert Logic.release_ahead?(detail(dated_movie(~D[2026-12-01]), nil), ~D[2026-09-14])
      assert Logic.release_ahead?(detail(dated_movie(nil), nil), ~D[2026-09-14])
      refute Logic.release_ahead?(detail(dated_movie(~D[2020-01-01]), nil), ~D[2026-09-14])
    end

    test "with the window, only a home release that has passed says no" do
      out = dated_movie(~D[2020-01-01])
      assert Logic.release_ahead?(detail(out, %ReleaseWindow{stage: :unreleased}), ~D[2026-09-14])
      assert Logic.release_ahead?(detail(out, %ReleaseWindow{stage: :theatrical}), ~D[2026-09-14])

      refute Logic.release_ahead?(
               detail(dated_movie(~D[2026-12-01]), %ReleaseWindow{stage: :home}),
               ~D[2026-09-14]
             )
    end

    test "an unknown window defers to the snapshot" do
      assert Logic.release_ahead?(
               detail(dated_movie(~D[2026-12-01]), %ReleaseWindow{stage: :unknown}),
               ~D[2026-09-14]
             )

      refute Logic.release_ahead?(
               detail(dated_movie(~D[2020-01-01]), %ReleaseWindow{stage: :unknown}),
               ~D[2026-09-14]
             )
    end

    defp detail(title, window, settled? \\ false),
      do: %TitleDetail{ref: Title.ref(title), title: title, release_window: window, settled?: settled?}

    defp dated_movie(release_date),
      do: Title.new!(%{tmdb_id: 1, media_type: :movie, name: "Movie A", release_date: release_date})
  end

  describe "tracking_attrs/2 — the tracking controls' facts, for every surface that draws them" do
    test "a title detail's facts" do
      show = Title.new!(%{tmdb_id: 2, media_type: :tv_series, name: "Sample Show"})

      detail = %TitleDetail{
        ref: Title.ref(show),
        title: show,
        settled?: false,
        planning_mode: :manually_select_release,
        acquisition?: true,
        downloads?: true
      }

      assert Logic.tracking_attrs(detail, ~D[2026-09-14]) == %{
               media_type: :tv_series,
               release_ahead?: true,
               approval_policy: "review",
               acquisition?: true,
               auto_grab?: true
             }
    end

    test "the same facts from a surface with no title detail" do
      movie = Title.new!(%{tmdb_id: 1, media_type: :movie, name: "Movie A"})

      facts = %{
        title: movie,
        release_window: %ReleaseWindow{stage: :home},
        settled?: false,
        planning_mode: :auto_select_best_release,
        acquisition?: false,
        downloads?: true
      }

      assert Logic.tracking_attrs(facts, ~D[2026-09-14]) == %{
               media_type: :movie,
               release_ahead?: false,
               approval_policy: "automatic",
               acquisition?: false,
               auto_grab?: true
             }
    end
  end

  describe "planning mode and scope words" do
    test "each mode has its label" do
      assert Logic.planning_mode_label(:auto_select_best_release) == "Auto-select best release"
      assert Logic.planning_mode_label(:manually_select_release) == "Manually select release"
    end

    test "each scope choice has its label" do
      assert Logic.download_scope_label(:first_missing_season) == "First missing season"
      assert Logic.download_scope_label(:everything) == "All seasons"
      assert Logic.download_scope_label(:latest_season) == "Latest season"
      assert Logic.download_scope_label(:choose_episodes) == "Choose episodes"
    end
  end

  describe "offered_scopes/1 — what the scope select lists for a series" do
    test "Latest season only when the series has more than one regular season" do
      assert Logic.offered_scopes(series_detail(%{number_of_seasons: 3})) ==
               [:first_missing_season, :everything, :latest_season, :choose_episodes]

      for count <- [1, nil] do
        assert Logic.offered_scopes(series_detail(%{number_of_seasons: count})) ==
                 [:first_missing_season, :everything, :choose_episodes]
      end
    end
  end

  describe "grab_rest_offered?/3 — the Grab new episodes as they air switch" do
    @today ~D[2026-11-05]

    test "an unlisted series with releases ahead, on a scope that plans" do
      assert Logic.grab_rest_offered?(series_detail(%{}), ModalState.new(), @today)

      assert Logic.grab_rest_offered?(
               series_detail(%{}),
               ModalState.choose_scope(ModalState.new(), :latest_season),
               @today
             )
    end

    test "not for a series with nothing ahead, one already on the watchlist, or the picker" do
      refute Logic.grab_rest_offered?(series_detail(%{settled?: true}), ModalState.new(), @today)

      for rung <- [:ignored, :list, :follow, :grab] do
        refute Logic.grab_rest_offered?(series_detail(%{rung: rung}), ModalState.new(), @today)
      end

      refute Logic.grab_rest_offered?(
               series_detail(%{}),
               ModalState.choose_scope(ModalState.new(), :choose_episodes),
               @today
             )
    end

    test "not for a movie" do
      movie =
        Title.new!(%{tmdb_id: 1, media_type: :movie, name: "Movie A", release_date: ~D[2027-01-01]})

      refute Logic.grab_rest_offered?(
               %TitleDetail{ref: Title.ref(movie), title: movie},
               ModalState.new(),
               @today
             )
    end
  end

  defp series_detail(overrides) do
    show = Title.new!(%{tmdb_id: 2, media_type: :tv_series, name: "Sample Show"})
    struct!(%TitleDetail{ref: Title.ref(show), title: show}, overrides)
  end

  describe "title_detail/2 planning mode" do
    test "carries the host's planning mode" do
      assert %{planning_mode: :auto_select_best_release} =
               Logic.title_detail(movie(), facts(%{planning_mode: :auto_select_best_release}))
    end

    test "defaults to manually selecting" do
      assert %{planning_mode: :manually_select_release} = Logic.title_detail(movie(), facts())
    end
  end

  describe "own_review/1" do
    test "the reader's review among a title's rows; nil when the reader has none or only other kinds" do
      mine = build_activity(%{sentiment: :like, text: "mine"})

      rows = [
        %{activity: build_activity(%{sentiment: :love}), author: person("Nick")},
        %{activity: build_activity(%{kind: :watched, sentiment: nil}), author: own_person()},
        %{activity: mine, author: own_person()}
      ]

      assert Logic.own_review(rows) == mine
      assert %{activity: ^mine, author: %{own?: true}} = Logic.own_review_row(rows)
      assert Logic.own_review([]) == nil
      assert Logic.own_review_row([]) == nil
      assert Logic.own_review([%{activity: build_activity(%{}), author: person("Nick")}]) == nil
    end
  end
end
