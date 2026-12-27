defmodule MediaCentaur.Library.Views.HeroCandidatesTest do
  use MediaCentaur.DataCase, async: false

  import MediaCentaur.TestFactory

  # Artwork is projected only when its file is on disk, so every test that
  # expects a served URL writes the file into a media directory registered
  # for the test (`register_media_dir/1`, `create_image_with_file/2`).
  @moduletag :tmp_dir

  setup %{tmp_dir: tmp_dir} do
    register_media_dir(tmp_dir)
    :ok
  end

  alias MediaCentaur.Library
  alias MediaCentaur.Library.MediaFileAvailability
  alias MediaCentaur.Library.Views
  alias MediaCentaur.Library.Views.HeroCandidates
  alias MediaCentaur.Library.Views.HeroCandidatesItem
  alias MediaCentaur.Topics

  @table :library_view_hero_candidates

  defp seed_hero_candidate(name) do
    movie = create_standalone_movie(%{name: name, description: "A synopsis for #{name}"})
    record_present(create_linked_file(%{movie_id: movie.id}))

    create_image_with_file(%{
      movie_id: movie.id,
      role: "backdrop",
      content_url: "#{movie.id}/backdrop.jpg",
      extension: "jpg"
    })

    movie
  end

  # Post-Phase-7 no-op (legacy hook from the library-presence-unification campaign).
  defp record_present(_file), do: :ok

  describe "Cache behaviour — relevant?/1" do
    test "accepts library entity-changed events" do
      assert HeroCandidates.relevant?({:entities_changed, %{entity_ids: ["x"]}})
    end

    test "accepts availability changes (file presence flips alter the result set)" do
      assert HeroCandidates.relevant?({:availability_changed, "/some/dir", :available})
      assert HeroCandidates.relevant?({:availability_changed, "/some/dir", :unavailable})
    end

    test "rejects unrelated messages" do
      refute HeroCandidates.relevant?(:something_else)
      refute HeroCandidates.relevant?({:watch_events_created, [%{}], nil})
      refute HeroCandidates.relevant?({:entity_progress_updated, %{}})
      refute HeroCandidates.relevant?({:other, "payload"})
    end
  end

  describe "refresh_cache/0" do
    test "populates the ETS table with view-model structs in candidate order" do
      seed_hero_candidate("Hero One")
      seed_hero_candidate("Hero Two")
      seed_hero_candidate("Hero Three")

      assert :ok = HeroCandidates.refresh_cache()

      items = Views.hero_candidates(limit: 10)

      assert length(items) == 3
      assert Enum.all?(items, &is_struct(&1, HeroCandidatesItem))
      assert Enum.all?(items, &(&1.backdrop_url != nil))
    end

    test "materializes the whole eligible set with no cap, readable without a limit" do
      for index <- 1..30, do: seed_hero_candidate("Hero #{index}")

      assert :ok = HeroCandidates.refresh_cache()

      assert length(Views.hero_candidates()) == 30
    end

    test "broadcasts {:library_view_updated, :hero_candidates} after refresh" do
      Phoenix.PubSub.subscribe(MediaCentaur.PubSub, Topics.library_views())

      seed_hero_candidate("Some Movie")

      assert :ok = HeroCandidates.refresh_cache()

      assert_receive {:library_view_updated, :hero_candidates}
    end

    test "is idempotent — repeat calls replace the snapshot, no leak" do
      seed_hero_candidate("Movie A")
      assert :ok = HeroCandidates.refresh_cache()
      assert length(Views.hero_candidates(limit: 10)) == 1

      seed_hero_candidate("Movie B")
      assert :ok = HeroCandidates.refresh_cache()
      assert length(Views.hero_candidates(limit: 10)) == 2

      assert :ok = HeroCandidates.refresh_cache()
      assert length(Views.hero_candidates(limit: 10)) == 2
    end
  end

  describe "Views.hero_candidates/1 — ETS path vs DB fallback" do
    test "falls back to DB query when the ETS table is absent" do
      seed_hero_candidate("Cold Read")

      assert :undefined = :ets.whereis(@table)

      [item] = Views.hero_candidates(limit: 5)
      assert item.name == "Cold Read"
      assert item.backdrop_url != nil
    end

    test "honours :limit on the ETS path" do
      Enum.each(1..5, fn i -> seed_hero_candidate("Movie #{i}") end)
      assert :ok = HeroCandidates.refresh_cache()

      assert length(Views.hero_candidates(limit: 3)) == 3
      assert length(Views.hero_candidates(limit: 100)) == 5
    end

    test "honours :limit on the DB-fallback path" do
      Enum.each(1..5, fn i -> seed_hero_candidate("Movie #{i}") end)

      assert :undefined = :ets.whereis(@table)

      assert length(Views.hero_candidates(limit: 3)) == 3
    end
  end

  describe "equivalence with Library.list_hero_candidates/1" do
    test "ETS-cached output matches Library.list_hero_candidates for the same DB state" do
      seed_hero_candidate("Movie One")
      seed_hero_candidate("Movie Two")

      :ok = HeroCandidates.refresh_cache()

      legacy = Library.list_hero_candidates(limit: 10)
      cached = Views.hero_candidates(limit: 10)

      assert length(legacy) == length(cached)

      legacy_ids = Enum.sort(Enum.map(legacy, & &1.id))
      cached_ids = Enum.sort(Enum.map(cached, & &1.id))
      assert legacy_ids == cached_ids

      Enum.each(Enum.zip(legacy, cached), fn {legacy_row, cached_item} ->
        assert legacy_row.id == cached_item.id
        assert legacy_row.name == cached_item.name
        assert legacy_row.backdrop_url == cached_item.backdrop_url
        assert legacy_row.overview == cached_item.overview
      end)
    end
  end

  describe "projection bounding" do
    # Every production caller reads this projection with no `:limit`
    # (HomeLive, LibraryLive, DownloadsLive, ArtworkWarmup) and then picks a
    # single hero from it. Without a cap in `refresh_cache/0` the ETS table
    # grows with the library and each of those reads copies the whole thing
    # out — carrying `overview`, `genres`, and four URLs per row — to render
    # one card. The cap keeps the rotation pool generous (7h rotation ×
    # @max_items ≈ 17 days before a title repeats) while bounding the cost.
    test "caps the cached projection at max_items/0 even when more candidates qualify" do
      overflow = HeroCandidates.max_items() + 1
      for index <- 1..overflow, do: seed_hero_candidate("Hero Candidate #{index}")

      assert :ok = HeroCandidates.refresh_cache()

      assert length(Views.hero_candidates()) == HeroCandidates.max_items()
    end

    test "an unlimited read still returns every cached row below the cap" do
      for index <- 1..3, do: seed_hero_candidate("Small Pool #{index}")

      assert :ok = HeroCandidates.refresh_cache()

      assert length(Views.hero_candidates()) == 3
    end
  end

  describe "HeroCandidatesItem struct" do
    test "enforces id and name" do
      assert_raise ArgumentError, fn ->
        struct!(HeroCandidatesItem, %{})
      end

      assert_raise ArgumentError, fn ->
        struct!(HeroCandidatesItem, %{id: "x"})
      end
    end

    test "permits nil values for the optional fields" do
      item = %HeroCandidatesItem{id: "id-1", name: "Name"}

      assert item.year == nil
      assert item.runtime_minutes == nil
      assert item.genres == nil
      assert item.overview == nil
      assert item.backdrop_url == nil
      assert item.logo_url == nil
    end
  end

  describe "artwork availability" do
    # A hero with no backdrop is not a hero: an entry whose media directory
    # is offline leaves the pool and returns when the drive does.
    test "an entry on an unavailable media directory is not a hero candidate" do
      seed_hero_candidate("Offline Hero")

      :persistent_term.put({MediaFileAvailability, :state}, %{"/media/test" => :unavailable})
      :ok = HeroCandidates.refresh_cache()

      assert Views.hero_candidates() == []

      :persistent_term.put({MediaFileAvailability, :state}, %{"/media/test" => :available})
      :ok = HeroCandidates.refresh_cache()

      assert [
               %HeroCandidatesItem{
                 name: "Offline Hero",
                 available?: true,
                 backdrop_url: "/media-images/" <> _
               }
             ] =
               Views.hero_candidates()
    end
  end

  describe "artwork on disk" do
    test "a candidate whose backdrop file is missing leaves the pool until the file is back" do
      movie = create_standalone_movie(%{name: "Fileless Hero", description: "A synopsis"})
      record_present(create_linked_file(%{movie_id: movie.id}))

      image =
        create_image(%{
          movie_id: movie.id,
          role: "backdrop",
          content_url: "#{movie.id}/backdrop.jpg",
          extension: "jpg"
        })

      :ok = HeroCandidates.refresh_cache()
      assert Views.hero_candidates() == []

      write_image_file(image)
      :ok = HeroCandidates.refresh_cache()
      assert [%HeroCandidatesItem{name: "Fileless Hero"}] = Views.hero_candidates()
    end
  end
end
