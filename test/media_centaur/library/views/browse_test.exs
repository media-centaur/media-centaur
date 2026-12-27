defmodule MediaCentaur.Library.Views.BrowseTest do
  @moduledoc """
  Spec tests for the `Library.Views.Browse` ETS-backed projection (ADR-041,
  Phase 3 Task A).

  Tests through the public read API only — `Library.Views.browse/1` and
  `Browse.refresh_cache/0`. No `:sys.get_state`, no direct `:ets.lookup`,
  no `GenServer.call` on the worker. PubSub-synchronised assertions use
  the derived `library:views` topic to wait for refresh completion.
  """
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

  alias MediaCentaur.Library.Events.EntitiesChanged
  alias MediaCentaur.Library.MediaFileAvailability
  alias MediaCentaur.Library.Views
  alias MediaCentaur.Library.Views.{Browse, BrowseItem}
  alias MediaCentaur.Topics

  @table :library_view_browse

  # Post-Phase-4 (library-presence-unification): `create_linked_file/1`
  # auto-stamps Library.FilePresence, so a linked file IS a present file.
  # Helper kept as a no-op so legacy seed code still reads clearly.
  defp record_present(_file), do: :ok

  # Helper for forcing distinct inserted_at timestamps in tests. Schema
  # columns are `:utc_datetime` (second precision), so two rows inserted
  # in the same test tick have identical `inserted_at` values — the
  # recent-first projection then sorts ambiguously. Backdating the row
  # via `Repo.update_all` gives the ordering test something deterministic
  # to assert on.
  defp backdate_inserted_at(movie_id, datetime) do
    import Ecto.Query

    {1, _} =
      MediaCentaur.Repo.update_all(
        from(m in MediaCentaur.Library.Movie, where: m.id == ^movie_id),
        set: [inserted_at: datetime]
      )

    :ok
  end

  # Seeds a standalone movie with a present file so the entity passes
  # presentable-filter queries. The factory hooks PlayableItem +
  # WatchedFile automatically when given :movie_id.
  defp seed_present_movie(name, overrides \\ %{}) do
    attrs = Map.merge(%{name: name}, overrides)
    movie = create_standalone_movie(attrs)
    record_present(create_linked_file(%{movie_id: movie.id}))
    movie
  end

  defp seed_present_tv_series(name) do
    series = create_tv_series(%{name: name})

    record_present(
      create_linked_file(%{
        tv_series_id: series.id,
        file_path: "/media/test/#{name}.S01E01.mkv"
      })
    )

    series
  end

  # A movie series only appears in the browse projection when it has at
  # least two child movies (singletons get hoisted to standalone movies
  # via `PresentableQueries.singleton_collection_movies/0`). Seed two
  # present children so the multi-child shape qualifies.
  defp seed_present_movie_series(name) do
    series = create_movie_series(%{name: name})

    record_present(
      create_linked_file(%{
        movie_series_id: series.id,
        file_path: "/media/test/#{name}.Part1.mkv"
      })
    )

    record_present(
      create_linked_file(%{
        movie_series_id: series.id,
        file_path: "/media/test/#{name}.Part2.mkv"
      })
    )

    series
  end

  defp seed_present_video_object(name) do
    vo = create_video_object(%{name: name})
    record_present(create_linked_file(%{video_object_id: vo.id}))
    vo
  end

  describe "Cache behaviour — relevant?/1" do
    test "accepts library entity-changed events" do
      assert Browse.relevant?({:entities_changed, %{entity_ids: ["x"]}})
    end

    test "accepts availability-changed events (drive mount / unmount)" do
      assert Browse.relevant?({:availability_changed, "/media/test", :available})
      assert Browse.relevant?({:availability_changed, "/media/test", :unavailable})
    end

    test "rejects unrelated messages" do
      refute Browse.relevant?(:something_else)
      refute Browse.relevant?({:watch_events_created, [%{}], nil})
      refute Browse.relevant?({:entity_progress_updated, %{}})
      refute Browse.relevant?({:other, "payload"})
    end
  end

  describe "cold start — refresh_cache/0 populates the ETS table" do
    test "returns empty when library is empty" do
      assert :ok = Browse.refresh_cache()
      assert Views.browse() == []
    end

    test "returns standalone movies ordered by inserted_at desc (recent-first)" do
      # Phase 3.1: Browse projection's display order is recent-first
      # ("what did I just add?") — the most natural Library default.
      # Other sort orders are applied by the LiveView consumer.
      #
      # Schema `:utc_datetime` columns are second-precision, so we
      # backdate two of the three rows explicitly rather than relying
      # on test-runtime timing.
      first = seed_present_movie("Movie A")
      second = seed_present_movie("Movie B")
      third = seed_present_movie("movie c")

      backdate_inserted_at(first.id, ~U[2020-01-01 00:00:00Z])
      backdate_inserted_at(second.id, ~U[2020-01-02 00:00:00Z])
      backdate_inserted_at(third.id, ~U[2020-01-03 00:00:00Z])

      assert :ok = Browse.refresh_cache()

      items = Views.browse()
      assert length(items) == 3
      assert Enum.all?(items, &is_struct(&1, BrowseItem))

      ids = Enum.map(items, & &1.id)
      assert ids == [third.id, second.id, first.id]
    end

    test "returns TV series, movie series, and video objects alongside movies" do
      seed_present_movie("Movie A")
      seed_present_tv_series("Series A")
      seed_present_movie_series("MSeries A")
      seed_present_video_object("VideoObject A")

      assert :ok = Browse.refresh_cache()

      items = Views.browse()
      kinds = Enum.sort(Enum.map(items, & &1.kind))

      assert kinds == [:movie, :movie_series, :tv_series, :video_object]
    end

    test "assigns rank in display order, starting at 0" do
      seed_present_movie("Movie A")
      seed_present_movie("Movie B")
      seed_present_movie("Movie C")

      assert :ok = Browse.refresh_cache()

      ranks = Enum.map(Views.browse(), & &1.rank)
      assert ranks == [0, 1, 2]
    end

    test "year is derived from container.date_published" do
      seed_present_movie("Year Movie", %{date_published: ~D[2010-06-01]})
      seed_present_movie("No-Year Movie", %{date_published: nil})

      assert :ok = Browse.refresh_cache()

      items = Views.browse()
      by_name = Map.new(items, &{&1.name, &1})

      assert by_name["Year Movie"].year == 2010
      assert by_name["No-Year Movie"].year == nil
    end

    test "date_published is the full Date (not just year)" do
      seed_present_movie("Dated Movie", %{date_published: ~D[2010-06-01]})
      seed_present_movie("Undated Movie", %{date_published: nil})

      assert :ok = Browse.refresh_cache()

      items = Views.browse()
      by_name = Map.new(items, &{&1.name, &1})

      assert by_name["Dated Movie"].date_published == ~D[2010-06-01]
      assert by_name["Undated Movie"].date_published == nil
    end

    test "poster_url is populated when entity has a poster image" do
      movie = seed_present_movie("Poster Movie")

      create_image_with_file(%{
        movie_id: movie.id,
        role: "poster",
        content_url: "#{movie.id}/poster.jpg",
        extension: "jpg"
      })

      seed_present_movie("No Poster Movie")

      assert :ok = Browse.refresh_cache()

      items = Views.browse()
      by_name = Map.new(items, &{&1.name, &1})

      assert by_name["Poster Movie"].poster_url == "/media-images/#{movie.id}/poster.jpg"
      assert by_name["No Poster Movie"].poster_url == nil
    end
  end

  describe "Views.browse/1 — filters" do
    test "respects :kind filter (movies only)" do
      seed_present_movie("Movie A")
      seed_present_tv_series("Series A")
      seed_present_video_object("VO A")

      assert :ok = Browse.refresh_cache()

      movies = Views.browse(kind: :movie)
      assert length(movies) == 1
      assert hd(movies).kind == :movie
      assert hd(movies).name == "Movie A"
    end

    test "respects :kind filter (tv_series only)" do
      seed_present_movie("Movie A")
      seed_present_tv_series("Series A")
      seed_present_tv_series("Series B")

      assert :ok = Browse.refresh_cache()

      tv = Views.browse(kind: :tv_series)
      assert length(tv) == 2
      assert Enum.all?(tv, &(&1.kind == :tv_series))
    end

    test "browse excludes entities with no present WatchedFile" do
      # A standalone movie WITH a present file.
      seed_present_movie("Present Movie")

      # A standalone movie WITHOUT a present file. The browse query uses
      # PresentableQueries, which already filters to entities with present
      # files, so a fileless entity never reaches the projection at all.
      _absent = create_standalone_movie(%{name: "Absent Movie"})

      assert :ok = Browse.refresh_cache()

      names = Enum.map(Views.browse(), & &1.name)
      assert "Present Movie" in names
      refute "Absent Movie" in names
    end
  end

  describe "refresh via library:updates" do
    test "newly created entity appears in next read after :entities_changed broadcast" do
      Phoenix.PubSub.subscribe(MediaCentaur.PubSub, Topics.library_views())

      # Prime the cache so we start from a known state.
      :ok = Browse.refresh_cache()
      assert_receive {:library_view_updated, :browse}, 1_000

      movie = seed_present_movie("Sample Movie")

      Phoenix.PubSub.broadcast(
        MediaCentaur.PubSub,
        Topics.library_updates(),
        {:entities_changed, %EntitiesChanged{entity_ids: [movie.id]}}
      )

      # The Cache.Worker is NOT running in tests (cache_children(:test) = [])
      # — drive the refresh manually then synchronise via the derived topic.
      :ok = Browse.refresh_cache()
      assert_receive {:library_view_updated, :browse}, 1_000

      assert [%BrowseItem{name: "Sample Movie"}] = Views.browse()
    end

    test "deleted entity disappears in next read after refresh" do
      movie = seed_present_movie("Will Be Gone")
      :ok = Browse.refresh_cache()
      assert [%BrowseItem{name: "Will Be Gone"}] = Views.browse()

      # Library has no public delete_movie/1 today (cascade deletes flow
      # from Library.Deletion when files disappear). For the projection
      # contract test it's the *absence* in the next refresh that
      # matters, not the deletion path — Repo.delete! is the most direct
      # way to simulate the post-delete DB state. Tests may touch Repo
      # directly; the production rule is "no Repo on the LiveView render
      # path", not "never in tests".
      MediaCentaur.Repo.delete!(movie)

      :ok = Browse.refresh_cache()
      assert Views.browse() == []
    end

    test "renamed entity's BrowseItem.name reflects the update after refresh" do
      # Library exposes `update_tv_series/2` but not `update_movie/2`
      # (see Library context API). Use a TVSeries here to stay on the
      # public context API for the rename contract.
      series = seed_present_tv_series("Old Name")
      :ok = Browse.refresh_cache()

      {:ok, _updated} = MediaCentaur.Library.Containers.update(series, %{name: "New Name"})

      :ok = Browse.refresh_cache()

      [item] = Views.browse()
      assert item.name == "New Name"
    end
  end

  describe "refresh via library:availability" do
    # The browse query is presence-aware: PresentableQueries.standalone_movies/0
    # already filters by `kf.state == :present`. A file flipping from
    # present to absent removes the entity from the projection's next
    # refresh; flipping back surfaces it again. The Cache.Worker drives
    # refreshes on availability_changed broadcasts in production.
    test "file becoming present surfaces the entity in next refresh" do
      # Post-Phase-4 (library-presence-unification): "presence" is now
      # structural — a WatchedFile exists iff its Library.FilePresence
      # exists (cascade-delete via FK). The "absent" baseline below is
      # the no-WatchedFile state; flipping to "present" means stamping
      # the WatchedFile.
      movie = create_standalone_movie(%{name: "Late Arrival"})

      :ok = Browse.refresh_cache()
      assert Views.browse() == []

      # File flips to present: stamp the WatchedFile.
      _file = create_linked_file(%{movie_id: movie.id})

      :ok = Browse.refresh_cache()
      assert [%BrowseItem{name: "Late Arrival"}] = Views.browse()
    end
  end

  describe "broadcast contract" do
    test "emits {:library_view_updated, :browse} on library:views after refresh" do
      Phoenix.PubSub.subscribe(MediaCentaur.PubSub, Topics.library_views())

      assert :ok = Browse.refresh_cache()

      assert_receive {:library_view_updated, :browse}, 1_000
    end

    test "broadcasts even when the projection is empty" do
      Phoenix.PubSub.subscribe(MediaCentaur.PubSub, Topics.library_views())

      assert :ok = Browse.refresh_cache()

      assert_receive {:library_view_updated, :browse}, 1_000
    end
  end

  describe "Views.browse/1 — ETS path vs DB fallback" do
    test "falls back to DB query when the ETS table is absent" do
      seed_present_movie("Cold Read")

      assert :undefined = :ets.whereis(@table)

      [item] = Views.browse()
      assert item.name == "Cold Read"
      assert item.kind == :movie
    end

    test "is idempotent — repeat refreshes replace the snapshot, no leak" do
      seed_present_movie("Movie A")
      assert :ok = Browse.refresh_cache()
      assert length(Views.browse()) == 1

      seed_present_movie("Movie B")
      assert :ok = Browse.refresh_cache()
      assert length(Views.browse()) == 2

      # Refreshing without DB changes preserves the snapshot.
      assert :ok = Browse.refresh_cache()
      assert length(Views.browse()) == 2
    end
  end

  describe "BrowseItem struct" do
    test "enforces :id, :kind, and :name" do
      assert_raise ArgumentError, fn ->
        struct!(BrowseItem, %{})
      end
    end

    test "is a typed struct, not a string-keyed map" do
      item = %BrowseItem{id: "id-1", kind: :movie, name: "Name"}

      assert is_struct(item, BrowseItem)
      assert item.year == nil
      assert item.date_published == nil
      assert item.poster_url == nil
      assert item.rank == nil
    end
  end

  describe "artwork availability" do
    test "an entry on an unavailable media directory carries no poster URL" do
      movie = seed_present_movie("Offline Movie")

      create_image_with_file(%{
        movie_id: movie.id,
        role: "poster",
        content_url: "#{movie.id}/poster.jpg",
        extension: "jpg"
      })

      :persistent_term.put({MediaFileAvailability, :state}, %{"/media/test" => :unavailable})
      :ok = Browse.refresh_cache()

      assert [%BrowseItem{available?: false, poster_url: nil}] = Views.browse()

      :persistent_term.put({MediaFileAvailability, :state}, %{"/media/test" => :available})
      :ok = Browse.refresh_cache()

      assert [%BrowseItem{available?: true, poster_url: "/media-images/" <> _}] = Views.browse()
    end

    test "the database fallback read applies availability the same way" do
      movie = seed_present_movie("Cold Offline Movie")

      create_image_with_file(%{
        movie_id: movie.id,
        role: "poster",
        content_url: "#{movie.id}/poster.jpg",
        extension: "jpg"
      })

      :persistent_term.put({MediaFileAvailability, :state}, %{"/media/test" => :unavailable})

      assert :undefined = :ets.whereis(@table)
      assert [%BrowseItem{available?: false, poster_url: nil}] = Views.browse()
    end
  end

  describe "artwork on disk" do
    # A poster row whose file is gone (a wiped or damaged image cache) is
    # a data defect: the projection withholds the URL, the card shows its
    # placeholder, and the Status page counts the row as missing artwork.
    test "an image whose file is missing projects no poster URL although the directory is available" do
      movie = seed_present_movie("Cacheless Movie")

      image =
        create_image(%{
          movie_id: movie.id,
          role: "poster",
          content_url: "#{movie.id}/poster.jpg",
          extension: "jpg"
        })

      :ok = Browse.refresh_cache()
      assert [%BrowseItem{available?: true, poster_url: nil}] = Views.browse()

      write_image_file(image)
      :ok = Browse.refresh_cache()
      assert [%BrowseItem{poster_url: "/media-images/" <> _}] = Views.browse()
    end
  end
end
