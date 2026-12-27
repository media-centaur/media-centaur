defmodule MediaCentaur.Pipeline.Stages.IngestTest do
  @moduledoc """
  Tests for the Ingest stage — broadcasts entity events to pipeline:publish.

  No TMDB stubs needed: Ingest consumes pre-built metadata, not TMDB data.
  Entity creation is tested in Library.InboundTest — these tests verify the
  broadcast event format and payload passthrough.
  """
  use MediaCentaur.DataCase, async: false

  alias MediaCentaur.Pipeline.Payload
  alias MediaCentaur.Pipeline.Stages.Ingest

  # Library.Inbound and Review.Intake don't start in test mode, so no
  # async DB conflicts from PubSub-triggered GenServer processing.

  setup do
    Phoenix.PubSub.subscribe(MediaCentaur.PubSub, MediaCentaur.Topics.pipeline_publish())
    :ok
  end

  defp movie_payload(overrides \\ %{}) do
    metadata =
      Map.merge(
        %{
          entity_type: :movie,
          entity_attrs: %{
            type: :movie,
            name: "Sample Movie",
            description: "An insomniac office worker...",
            date_published: ~D[1999-10-15],
            content_url: "/media/Sample.Title.Fi.1999.mkv",
            url: "https://www.themoviedb.org/movie/550"
          },
          images: [
            %{role: "poster", url: "https://image.tmdb.org/poster.jpg"}
          ],
          identifier: %{source: "tmdb", external_id: "550"},
          child_movie: nil,
          season: nil,
          extra: nil
        },
        overrides[:metadata] || %{}
      )

    %Payload{
      file_path: "/media/Sample.Title.Fi.1999.mkv",
      media_directory: "/media",
      tmdb_id: overrides[:tmdb_id] || 550,
      tmdb_type: overrides[:tmdb_type] || :movie,
      metadata: metadata
    }
  end

  # ---------------------------------------------------------------------------
  # Broadcast format
  # ---------------------------------------------------------------------------

  describe "entity publication" do
    test "broadcasts entity_published event with correct format" do
      payload = movie_payload()

      assert {:ok, result} = Ingest.run(payload)
      assert result.file_path == payload.file_path

      assert_receive {:entity_published, event}
      assert event.entity_type == :movie
      assert event.entity_attrs.name == "Sample Movie"
      assert event.identifier == %{source: "tmdb", external_id: "550"}
      assert event.file_path == "/media/Sample.Title.Fi.1999.mkv"
      assert event.media_dir == "/media"
      assert [%{role: "poster"}] = event.images
      assert event.child_movie == nil
      assert event.season == nil
      assert event.extra == nil
    end

    test "parks a flagged TV file in the episode-mapping queue" do
      payload = %Payload{
        file_path: "/media/TV/Sample.Show.S02E01.mkv",
        media_directory: "/media/TV",
        tmdb_id: 4242,
        tmdb_type: :tv,
        metadata: %{
          entity_type: :tv_series,
          entity_attrs: %{type: :tv_series, name: "Sample Show"},
          identifier: %{source: "tmdb", external_id: "4242"},
          images: [],
          season: nil,
          child_movie: nil,
          extra: nil,
          divert: %{
            tmdb_id: 4242,
            series_title: "Sample Show",
            claimed_season: 2,
            claimed_episode: 1,
            claimed_title: nil
          }
        }
      }

      assert {:ok, _result} = Ingest.run(payload)

      assert [awaiting] = MediaCentaur.EpisodeMapping.list_awaiting()
      assert awaiting.file_path == "/media/TV/Sample.Show.S02E01.mkv"
      assert awaiting.tmdb_id == 4242
      assert awaiting.claimed_season == 2
    end

    # The library links nothing for a parked file on purpose. The event says
    # so, and the library reports `{:file_parked, path}` rather than a link
    # that failed — Review must not reopen a file the episode-mapping queue
    # owns.
    test "a parked file's event says it is parked" do
      payload = %Payload{
        file_path: "/media/TV/Sample.Show.S02E01.mkv",
        media_directory: "/media/TV",
        tmdb_id: 4242,
        tmdb_type: :tv,
        metadata: %{
          entity_type: :tv_series,
          entity_attrs: %{type: :tv_series, name: "Sample Show"},
          identifier: %{source: "tmdb", external_id: "4242"},
          images: [],
          season: nil,
          child_movie: nil,
          extra: nil,
          divert: %{
            tmdb_id: 4242,
            series_title: "Sample Show",
            claimed_season: 2,
            claimed_episode: 1,
            claimed_title: nil
          }
        }
      }

      assert {:ok, _result} = Ingest.run(payload)

      assert_receive {:entity_published, event}
      assert event.parked == true
    end

    test "an event for a file that is not parked says so" do
      assert {:ok, _result} = Ingest.run(movie_payload())

      assert_receive {:entity_published, event}
      assert event.parked == false
    end

    test "broadcasts collection event with child_movie" do
      payload = %Payload{
        file_path: "/media/The.Shadowy.Sentinel.2008.mkv",
        media_directory: "/media",
        tmdb_id: 155,
        tmdb_type: :movie,
        metadata: %{
          entity_type: :movie_series,
          entity_attrs: %{
            type: :movie_series,
            name: "Sample Movie Collection"
          },
          images: [],
          identifier: %{source: "tmdb_collection", external_id: "263"},
          child_movie: %{
            attrs: %{
              tmdb_id: "155",
              name: "Sample Movie Two",
              content_url: "/media/The.Shadowy.Sentinel.2008.mkv",
              position: 1
            },
            images: [],
            identifier: %{source: "tmdb", external_id: "155"}
          },
          season: nil,
          extra: nil
        }
      }

      assert {:ok, _result} = Ingest.run(payload)

      assert_receive {:entity_published, event}
      assert event.entity_type == :movie_series
      assert event.child_movie.attrs.name == "Sample Movie Two"
      assert event.media_dir == "/media"
    end

    test "broadcasts TV event with season and episode" do
      payload = %Payload{
        file_path: "/media/TV/Sample.Show.S01E01.mkv",
        media_directory: "/media/TV",
        tmdb_id: 1396,
        tmdb_type: :tv,
        metadata: %{
          entity_type: :tv_series,
          entity_attrs: %{
            type: :tv_series,
            name: "Sample Show",
            number_of_seasons: 5
          },
          images: [],
          identifier: %{source: "tmdb", external_id: "1396"},
          child_movie: nil,
          season: %{
            season_number: 1,
            name: "Season 1",
            number_of_episodes: 7,
            episodes: [
              %{
                attrs: %{
                  episode_number: 1,
                  name: "Pilot",
                  content_url: "/media/TV/Sample.Show.Eight.S01E01.mkv"
                },
                images: []
              }
            ]
          },
          extra: nil
        }
      }

      assert {:ok, _result} = Ingest.run(payload)

      assert_receive {:entity_published, event}
      assert event.entity_type == :tv_series
      assert event.season.season_number == 1
      assert [%{attrs: %{name: "Pilot"}}] = event.season.episodes
      assert event.media_dir == "/media/TV"
    end
  end

  # ---------------------------------------------------------------------------
  # Error handling
  # ---------------------------------------------------------------------------

  describe "error handling" do
    test "nil metadata raises" do
      # Built at runtime: the type checker already rejects a literal nil
      # here; the test pins the runtime failure mode.
      payload = %Payload{metadata: Function.identity(nil)}

      assert_raise BadMapError, fn ->
        Ingest.run(payload)
      end
    end
  end
end
