defmodule MediaCentaur.Pipeline.Stages.FetchMetadataTest do
  # Sync because this drives TMDB failures through `TMDB.Client`, whose
  # every outcome is folded into `MediaCentaur.IntegrationAvailability` —
  # global state an async test may not write (MC0036). `DataCase` because
  # every detail fetch now writes through to `TMDB.Store`.
  use MediaCentaur.DataCase, async: false

  alias MediaCentaur.Pipeline.Payload
  alias MediaCentaur.Pipeline.Stages.FetchMetadata

  import MediaCentaur.TestFactory
  import MediaCentaur.TmdbStubs

  setup do
    setup_tmdb_client()
  end

  defp payload_for(overrides \\ %{}) do
    parsed = build_parser_result(Map.drop(overrides, [:tmdb_id, :tmdb_type]))

    %Payload{
      file_path: parsed.file_path,
      parsed: parsed,
      tmdb_id: overrides[:tmdb_id] || 550,
      tmdb_type: overrides[:tmdb_type] || :movie
    }
  end

  # ---------------------------------------------------------------------------
  # Standalone movie
  # ---------------------------------------------------------------------------

  describe "standalone movie" do
    test "fetches movie details and builds metadata" do
      stub_routes([{"/movie/550", movie_detail()}])

      payload = payload_for()

      assert {:ok, result} = FetchMetadata.run(payload)
      metadata = result.metadata

      assert metadata.entity_type == :movie
      assert metadata.entity_attrs.name == "Sample Movie"
      assert metadata.entity_attrs.type == :movie
      # Library Schema v2 Phase 2 Task I — the file path lives on the
      # published event (added by `Pipeline.Stages.Ingest`), not on the
      # metadata's entity attrs.
      refute Map.has_key?(metadata.entity_attrs, :content_url)
      assert metadata.identifier == %{source: "tmdb", external_id: "550"}
      refute metadata.images == []
      assert Enum.any?(metadata.images, &(&1.role == "poster"))
      assert is_nil(metadata.child_movie)
      assert is_nil(metadata.season)
    end

    test "includes backdrop image when available" do
      stub_routes([{"/movie/550", movie_detail()}])

      payload = payload_for()

      assert {:ok, result} = FetchMetadata.run(payload)
      assert Enum.any?(result.metadata.images, &(&1.role == "backdrop"))
    end
  end

  # ---------------------------------------------------------------------------
  # Movie in collection
  # ---------------------------------------------------------------------------

  describe "movie in collection" do
    test "fetches collection details and builds movie series metadata" do
      stub_routes([
        {"/movie/155", movie_in_collection_detail()},
        {"/collection/263", collection_detail()}
      ])

      payload = payload_for(%{tmdb_id: 155, title: "Sample Movie Two", year: 2008})

      assert {:ok, result} = FetchMetadata.run(payload)
      metadata = result.metadata

      assert metadata.entity_type == :movie_series
      assert metadata.entity_attrs.name == "Sample Movie Collection"
      assert metadata.identifier == %{source: "tmdb_collection", external_id: "263"}

      child = metadata.child_movie
      assert child != nil
      assert child.attrs.name == "Sample Movie Two"
      assert child.identifier == %{source: "tmdb", external_id: "155"}
      assert child.attrs.position == 1
    end

    test "child movie attrs carry the full standalone-movie metadata" do
      stub_routes([
        {"/movie/155",
         movie_in_collection_detail(%{
           "status" => "Released",
           "vote_count" => 1234,
           "tagline" => "A sample tagline.",
           "credits" => %{
             "cast" => [
               %{
                 "id" => 42,
                 "name" => "Sample Actor",
                 "character" => "Lead",
                 "profile_path" => "/actor.jpg",
                 "order" => 0
               }
             ],
             "crew" => [
               %{"department" => "Directing", "job" => "Director", "name" => "A. Director"}
             ]
           }
         })},
        {"/collection/263", collection_detail()}
      ])

      payload = payload_for(%{tmdb_id: 155, title: "Sample Movie Two", year: 2008})

      assert {:ok, result} = FetchMetadata.run(payload)
      attrs = result.metadata.child_movie.attrs

      assert [%{"name" => "Sample Actor", "character" => "Lead"}] = attrs.cast
      assert [%{"name" => "A. Director", "job" => "Director"}] = attrs.crew
      assert attrs.genres == ["Drama"]
      assert attrs.status == :released
      assert attrs.vote_count == 1234
      assert attrs.tagline == "A sample tagline."
      assert attrs.director == "A. Director"
      assert attrs.position == 1
    end

    test "handles collection fetch failure gracefully" do
      stub_routes([
        {"/movie/155", movie_in_collection_detail()},
        {"/collection/263", {:error, 500}}
      ])

      payload = payload_for(%{tmdb_id: 155, title: "Sample Movie Two", year: 2008})

      assert {:ok, result} = FetchMetadata.run(payload)
      metadata = result.metadata

      assert metadata.entity_type == :movie_series
      assert metadata.entity_attrs.name == "Sample Movie Collection"
      assert metadata.child_movie.attrs.position == 0

      # Even when the collection fetch fails we must carry the collection's
      # TMDB id, so the MovieSeries gets a `tmdb_collection` ExternalId. Without
      # it the container is un-findable (the next movie mints a duplicate) and
      # un-repairable (image-repair skips owners with no tmdb id).
      assert metadata.entity_attrs.tmdb_id == "263"
    end
  end

  # ---------------------------------------------------------------------------
  # TV series
  # ---------------------------------------------------------------------------

  describe "TV series" do
    test "the season's episode list carries every episode with its air date" do
      stub_routes([
        {"/tv/1396/season/1",
         season_detail(%{
           "episodes" => [
             %{"episode_number" => 1, "name" => "Pilot", "air_date" => "2020-01-01"},
             %{"episode_number" => 2, "name" => "Second Sample", "air_date" => ""},
             %{"episode_number" => 3, "name" => "Third Sample", "air_date" => "2199-01-01"}
           ]
         })},
        {"/tv/1396", tv_detail()}
      ])

      payload =
        payload_for(%{
          tmdb_id: 1396,
          tmdb_type: :tv,
          title: "Sample Show",
          year: 2008,
          type: :tv,
          season: 1,
          episode: 1,
          file_path: "/media/TV/Sample.Show.S01E01.mkv"
        })

      assert {:ok, result} = FetchMetadata.run(payload)

      assert [one, two, three] = result.metadata.season.episode_list
      assert one == %{episode_number: 1, name: "Pilot", air_date: "2020-01-01"}
      assert two.air_date == nil
      assert three.air_date == "2199-01-01"
    end

    test "fetches TV and season details" do
      stub_routes([
        {"/tv/1396/season/1", season_detail()},
        {"/tv/1396", tv_detail()}
      ])

      payload =
        payload_for(%{
          tmdb_id: 1396,
          tmdb_type: :tv,
          title: "Sample Show",
          year: 2008,
          type: :tv,
          season: 1,
          episode: 1,
          file_path: "/media/TV/Sample.Show.S01E01.mkv"
        })

      assert {:ok, result} = FetchMetadata.run(payload)
      metadata = result.metadata

      assert metadata.entity_type == :tv_series
      assert metadata.entity_attrs.name == "Sample Show"
      assert metadata.entity_attrs.number_of_seasons == 5
      assert metadata.identifier == %{source: "tmdb", external_id: "1396"}

      season = metadata.season
      assert season.season_number == 1
      assert season.name == "Season 1"
      assert Enum.map(season.episode_list, & &1.episode_number) == [1, 2]

      assert [episode] = season.episodes
      assert episode.attrs.episode_number == 1
      assert episode.attrs.name == "Pilot"
      # Library Schema v2 Phase 2 Task I — the file path lives on the
      # published event (added by `Pipeline.Stages.Ingest`), not on the
      # episode attrs.
      refute Map.has_key?(episode.attrs, :content_url)
    end

    test "includes episode thumbnail when available" do
      stub_routes([
        {"/tv/1396/season/1", season_detail()},
        {"/tv/1396", tv_detail()}
      ])

      payload =
        payload_for(%{
          tmdb_id: 1396,
          tmdb_type: :tv,
          type: :tv,
          season: 1,
          episode: 1,
          file_path: "/media/TV/Sample.Show.S01E01.mkv"
        })

      assert {:ok, result} = FetchMetadata.run(payload)
      assert [episode] = result.metadata.season.episodes

      assert length(episode.images) == 1
      assert hd(episode.images).role == "thumb"
    end

    test "a file named for a range states every episode it covers, each with its own details" do
      season = season_detail()

      stub_routes([
        {"/tv/1396/season/1", season},
        {"/tv/1396", tv_detail()}
      ])

      payload =
        payload_for(%{
          tmdb_id: 1396,
          tmdb_type: :tv,
          type: :tv,
          season: 1,
          episode: 1,
          last_episode: 2,
          file_path: "/media/TV/Sample.Show.S01E01-E02.mkv"
        })

      assert {:ok, result} = FetchMetadata.run(payload)

      assert Enum.map(result.metadata.season.episodes, &{&1.attrs.episode_number, &1.attrs.name}) ==
               Enum.map(season["episodes"], &{&1["episode_number"], &1["name"]})
    end

    test "a range states every episode when TMDB's season fetch fails" do
      stub_routes([
        {"/tv/1396/season/1", {:error, 500}},
        {"/tv/1396", tv_detail()}
      ])

      payload =
        payload_for(%{
          tmdb_id: 1396,
          tmdb_type: :tv,
          type: :tv,
          season: 1,
          episode: 1,
          last_episode: 3,
          file_path: "/media/TV/Sample.Show.S01E01-E03.mkv"
        })

      assert {:ok, result} = FetchMetadata.run(payload)
      assert Enum.map(result.metadata.season.episodes, & &1.attrs.episode_number) == [1, 2, 3]
    end

    test "builds minimal season when TMDB season fetch fails" do
      stub_routes([
        {"/tv/1396/season/1", {:error, 500}},
        {"/tv/1396", tv_detail()}
      ])

      payload =
        payload_for(%{
          tmdb_id: 1396,
          tmdb_type: :tv,
          type: :tv,
          season: 1,
          episode: 1,
          file_path: "/media/TV/Sample.Show.S01E01.mkv"
        })

      assert {:ok, result} = FetchMetadata.run(payload)
      season = result.metadata.season

      assert season.season_number == 1
      assert season.name == "Season 1"
      assert season.episode_list == []
      assert [%{attrs: %{episode_number: 1}}] = season.episodes
      assert [%{images: []}] = season.episodes
    end

    test "diverts to episode mapping when the parsed season isn't in TMDB's season list" do
      # TMDB lists seasons 0 and 1; a file labelled S02 is the cour /
      # absolute-numbering case — divert instead of minting a phantom.
      stub_routes([
        {"/tv/1396", tv_detail(%{"seasons" => [%{"season_number" => 0}, %{"season_number" => 1}]})}
      ])

      payload =
        payload_for(%{
          tmdb_id: 1396,
          tmdb_type: :tv,
          type: :tv,
          season: 2,
          episode: 1,
          file_path: "/media/TV/Sample.Show.S02E01.mkv"
        })

      assert {:ok, result} = FetchMetadata.run(payload)
      metadata = result.metadata

      # No phantom season is built.
      assert metadata.season == nil
      assert metadata.divert.tmdb_id == 1396
      assert metadata.divert.claimed_season == 2
      assert metadata.divert.claimed_episode == 1
    end

    # 2026-09-29 (campaign `review-coherence`): a TV file whose name numbers
    # no episode has no position to place it at. It used to be ingested with
    # nothing to link, sent back to Review, and placed there by hand; the
    # episode-mapping queue is where a position is decided.
    test "diverts a TV file whose name numbers no episode, keeping its year" do
      stub_routes([{"/tv/1396", tv_detail(%{"seasons" => [%{"season_number" => 1}]})}])

      payload =
        payload_for(%{
          tmdb_id: 1396,
          tmdb_type: :tv,
          type: :movie,
          title: "Sample Special",
          year: 2025,
          season: nil,
          episode: nil,
          file_path: "/media/TV/Sample Special 2025/Sample.Special.2025.1080p.WEBRip.mp4"
        })

      assert {:ok, result} = FetchMetadata.run(payload)

      assert result.metadata.season == nil

      assert %{tmdb_id: 1396, claimed_season: nil, claimed_episode: nil, claimed_year: 2025} =
               result.metadata.divert
    end

    test "diverts a TV file whose name numbers a season but no episode" do
      stub_routes([{"/tv/1396", tv_detail(%{"seasons" => [%{"season_number" => 1}]})}])

      payload =
        payload_for(%{
          tmdb_id: 1396,
          tmdb_type: :tv,
          type: :tv,
          season: 1,
          episode: nil,
          file_path: "/media/TV/Sample.Show.S01.1080p.mkv"
        })

      assert {:ok, result} = FetchMetadata.run(payload)
      assert %{claimed_season: 1, claimed_episode: nil} = result.metadata.divert
    end

    test "does not divert a bonus feature — it has no episode of its own" do
      stub_routes([
        {"/tv/1396/season/1", season_detail()},
        {"/tv/1396", tv_detail(%{"seasons" => [%{"season_number" => 1}]})}
      ])

      payload =
        payload_for(%{
          tmdb_id: 1396,
          tmdb_type: :tv,
          type: :extra,
          title: "Behind the Scenes",
          season: 1,
          episode: nil,
          file_path: "/media/TV/Sample Show/Season 1/Extras/Behind the Scenes.mkv"
        })

      assert {:ok, result} = FetchMetadata.run(payload)
      assert result.metadata.divert == nil
      assert result.metadata.extra.name == "Behind the Scenes"
    end

    test "does not divert when the parsed season is canonical" do
      stub_routes([
        {"/tv/1396/season/1", season_detail()},
        {"/tv/1396", tv_detail(%{"seasons" => [%{"season_number" => 1}]})}
      ])

      payload =
        payload_for(%{
          tmdb_id: 1396,
          tmdb_type: :tv,
          type: :tv,
          season: 1,
          episode: 1,
          file_path: "/media/TV/Sample.Show.S01E01.mkv"
        })

      assert {:ok, result} = FetchMetadata.run(payload)
      assert result.metadata.divert == nil
      assert result.metadata.season.season_number == 1
    end
  end

  # ---------------------------------------------------------------------------
  # The store (ADR-071)
  # ---------------------------------------------------------------------------

  describe "reading the store" do
    alias MediaCentaur.TMDB.Store

    defp full_credits do
      cast =
        for n <- 1..12, do: %{"id" => n, "name" => "Person #{n}", "character" => "C#{n}", "order" => n}

      crew = [
        %{"id" => 90, "name" => "A. Director", "department" => "Directing", "job" => "Director"},
        %{"id" => 91, "name" => "A. Writer", "department" => "Writing", "job" => "Writer"}
      ]

      %{"cast" => cast, "crew" => crew}
    end

    defp owned_series do
      series = create_tv_series(%{name: "Sample Show"})
      create_external_id(%{tv_series_id: series.id, source: "tmdb", external_id: "1396"})

      create_title_record(%{
        tmdb_id: 1396,
        media_type: :tv_series,
        payload: tv_detail(%{"id" => 1396, "seasons" => [%{"season_number" => 1}]})
      })

      series
    end

    defp episode_payload do
      payload_for(%{
        tmdb_id: 1396,
        tmdb_type: :tv,
        type: :tv,
        season: 1,
        episode: 1,
        file_path: "/media/TV/Sample.Show.S01E01.mkv"
      })
    end

    test "a series the library owns is not fetched for a new episode: the stored copy serves" do
      owned_series()
      # TMDB now answers the series with an error; only the season is asked for.
      stub_routes([{"/tv/1396/season/1", season_detail()}, {"/tv/1396", {:error, 500}}])

      assert {:ok, result} = FetchMetadata.run(episode_payload())
      assert result.metadata.entity_attrs.name == "Sample Show"
      assert hd(result.metadata.season.episodes).attrs.name == "Pilot"
    end

    test "a movie the library owns is read from the store" do
      movie = create_movie(%{name: "Sample Movie"})
      create_external_id(%{movie_id: movie.id, source: "tmdb", external_id: "550"})
      create_title_record(%{tmdb_id: 550, media_type: :movie})
      stub_tmdb_error("/movie/550", 500)

      assert {:ok, result} = FetchMetadata.run(payload_for())
      assert result.metadata.entity_attrs.name == "Sample Movie"
    end

    test "a new movie is fetched whole: the entity carries every credit, the record keeps ten" do
      stub_routes([{"/movie/550", movie_detail(%{"credits" => full_credits()})}])

      assert {:ok, result} = FetchMetadata.run(payload_for())
      attrs = result.metadata.entity_attrs

      assert length(attrs.cast) == 12
      assert Enum.any?(attrs.crew, &(&1["job"] == "Writer"))
      assert length(Store.get({550, :movie}).payload["credits"]["cast"]) == 10
    end

    test "an episode the library holds reads the stored season" do
      series = owned_series()
      season = create_season(%{tv_series_id: series.id, season_number: 1})

      create_episode(%{
        season_id: season.id,
        episode_number: 1,
        content_url: "/media/TV/Sample.Show.S01E01.mkv"
      })

      create_season_record(%{
        tmdb_id: 1396,
        season_number: 1,
        payload:
          season_detail(%{
            "episodes" => [
              %{"episode_number" => 1, "name" => "Stored Pilot", "air_date" => "2020-01-01"}
            ]
          })
      })

      stub_tmdb_error("/tv/1396", 500)

      assert {:ok, result} = FetchMetadata.run(episode_payload())
      assert hd(result.metadata.season.episodes).attrs.name == "Stored Pilot"
    end

    test "a new episode fetches its season whole even when the store holds it: the guest stars are its credits" do
      owned_series()
      create_season_record(%{tmdb_id: 1396, season_number: 1})

      stub_routes([
        {"/tv/1396/season/1",
         season_detail(%{
           "credits" => %{"cast" => [%{"id" => 7, "name" => "Regular", "order" => 0}]},
           "episodes" => [
             %{
               "episode_number" => 1,
               "name" => "Pilot",
               "guest_stars" => [%{"id" => 8, "name" => "Guest"}]
             }
           ]
         })},
        {"/tv/1396", {:error, 500}}
      ])

      assert {:ok, result} = FetchMetadata.run(episode_payload())
      assert hd(result.metadata.season.episodes).attrs.cast_person_ids == [7, 8]
      refute Map.has_key?(Store.get_season(1396, 1).payload, "credits")
    end
  end

  # ---------------------------------------------------------------------------
  # Errors
  # ---------------------------------------------------------------------------

  describe "errors" do
    test "movie detail fetch failure returns error" do
      stub_tmdb_error("/movie/550", 500)

      payload = payload_for()

      assert {:error, _reason} = FetchMetadata.run(payload)
    end

    test "TV detail fetch failure returns error" do
      stub_tmdb_error("/tv/1396", 500)

      payload =
        payload_for(%{
          tmdb_id: 1396,
          tmdb_type: :tv,
          type: :tv,
          season: 1,
          episode: 1
        })

      assert {:error, _reason} = FetchMetadata.run(payload)
    end
  end

  # The Status page's metadata-activity feed is fed by this event — it's the
  # one piece of enrichment signal that carries the resolved title (the stage
  # wrapper's telemetry only knows the file path). A failed fetch emits nothing.
  describe "enrichment telemetry" do
    setup do
      test_pid = self()

      :telemetry.attach(
        "test-metadata-enriched",
        [:media_centaur, :metadata, :enriched],
        fn _event, _measurements, metadata, _config ->
          send(test_pid, {:enriched, metadata})
        end,
        nil
      )

      on_exit(fn -> :telemetry.detach("test-metadata-enriched") end)
    end

    test "emits a metadata.enriched event with kind and title on movie success" do
      stub_routes([{"/movie/550", movie_detail()}])

      assert {:ok, _result} = FetchMetadata.run(payload_for())

      assert_received {:enriched, metadata}
      assert metadata.kind == :movie
      assert metadata.title == "Sample Movie"
    end

    test "emits nothing when the fetch fails" do
      stub_tmdb_error("/movie/550", 500)

      assert {:error, _reason} = FetchMetadata.run(payload_for())

      refute_received {:enriched, _metadata}
    end
  end

  describe "a TV file whose name numbers an episode and no season" do
    defp fansub_payload do
      payload_for(%{
        tmdb_id: 1396,
        tmdb_type: :tv,
        type: :tv,
        title: "Sample Show",
        season: nil,
        episode: 1,
        file_path: "/downloads/[Group] Sample Show - 01 [246819ED].mkv"
      })
    end

    test "is season 1 on a one-season show, and is not diverted" do
      stub_routes([
        {"/tv/1396/season/1", season_detail()},
        {"/tv/1396",
         tv_detail(%{
           "number_of_seasons" => 1,
           "seasons" => [%{"season_number" => 0}, %{"season_number" => 1}]
         })}
      ])

      assert {:ok, result} = FetchMetadata.run(fansub_payload())

      assert result.metadata.divert == nil
      assert result.metadata.season.season_number == 1
      assert hd(result.metadata.season.episodes).attrs.episode_number == 1
    end

    test "diverts on a show with several seasons, claiming no season" do
      stub_routes([
        {"/tv/1396", tv_detail(%{"seasons" => [%{"season_number" => 1}, %{"season_number" => 2}]})}
      ])

      assert {:ok, result} = FetchMetadata.run(fansub_payload())

      assert result.metadata.season == nil
      assert %{claimed_season: nil, claimed_episode: 1} = result.metadata.divert
    end

    test "diverts when its number is past the end of that one season, claiming no season" do
      stub_routes([
        {"/tv/1396",
         tv_detail(%{
           "number_of_seasons" => 1,
           "seasons" => [
             %{"season_number" => 0, "episode_count" => 3},
             %{"season_number" => 1, "episode_count" => 13}
           ]
         })}
      ])

      payload =
        payload_for(%{
          tmdb_id: 1396,
          tmdb_type: :tv,
          type: :tv,
          title: "Sample Show",
          season: nil,
          episode: 14,
          file_path: "/downloads/[Group] Sample Show - 14 [246819ED].mkv"
        })

      assert {:ok, result} = FetchMetadata.run(payload)

      assert result.metadata.season == nil
      assert %{claimed_season: nil, claimed_episode: 14} = result.metadata.divert
    end

    # Until ADR-086 a stated season kept a number past TMDB's list, on the
    # premise that the list lags an airing show. That rule linked a
    # release's wrongly numbered finale as an episode the season does not
    # have. Import now fetches the season fresh for an episode the library
    # lacks, and a number the fresh list does not hold waits for a person.
    test "a name that states its season waits when its number is past TMDB's list" do
      stub_routes([
        {"/tv/1396/season/1", season_detail()},
        {"/tv/1396",
         tv_detail(%{
           "number_of_seasons" => 1,
           "seasons" => [%{"season_number" => 1, "episode_count" => 13}]
         })}
      ])

      payload =
        payload_for(%{
          tmdb_id: 1396,
          tmdb_type: :tv,
          type: :tv,
          title: "Sample Show",
          season: 1,
          episode: 14,
          file_path: "/downloads/Sample.Show.S01E14.1080p.WEB-DL.mkv"
        })

      assert {:ok, result} = FetchMetadata.run(payload)

      assert result.metadata.season == nil
      assert %{claimed_season: 1, claimed_episode: 14} = result.metadata.divert
    end
  end

  describe "a TV file's length against the episode it claims" do
    defp episode_payload(duration_seconds) do
      %{
        payload_for(%{
          tmdb_id: 1396,
          tmdb_type: :tv,
          type: :tv,
          title: "Sample Show",
          season: 1,
          episode: 1,
          file_path: "/downloads/Sample.Show.S01E01.1080p.WEB-DL.mkv"
        })
        | duration_seconds: duration_seconds
      }
    end

    setup do
      stub_routes([
        {"/tv/1396/season/1",
         season_detail(%{
           "season_number" => 1,
           "episodes" => [
             %{"episode_number" => 1, "name" => "First", "runtime" => 21},
             %{"episode_number" => 2, "name" => "Second", "runtime" => 21}
           ]
         })},
        {"/tv/1396",
         tv_detail(%{
           "number_of_seasons" => 1,
           "seasons" => [%{"season_number" => 1, "episode_count" => 2}]
         })}
      ])

      :ok
    end

    test "links a file near the episode's runtime" do
      assert {:ok, result} = FetchMetadata.run(episode_payload(1250))

      assert result.metadata.divert == nil
      assert hd(result.metadata.season.episodes).attrs.episode_number == 1
    end

    test "links a file that could not be probed" do
      assert {:ok, result} = FetchMetadata.run(episode_payload(nil))

      assert result.metadata.divert == nil
    end

    test "parks a file twice the episode's runtime instead of linking it" do
      assert {:ok, result} = FetchMetadata.run(episode_payload(2496))

      assert result.metadata.season == nil
      assert %{claimed_season: 1, claimed_episode: 1} = result.metadata.divert
    end
  end
end
