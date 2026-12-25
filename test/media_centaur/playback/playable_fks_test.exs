defmodule MediaCentaur.Playback.PlayableFksTest do
  @moduledoc """
  Pure per-type dispatch shared by `Resolver` and `SessionRecovery`. The
  module exists so the entity-type → FK mapping cannot drift between those
  two callers, which makes an unrecognised type falling through to the
  catch-all the failure worth pinning.
  """
  use MediaCentaur.Case, async: true

  alias MediaCentaur.Playback.PlayableFks

  defp tv_series(episodes) do
    %{
      type: :tv_series,
      id: "series-1",
      seasons: [
        %{
          season_number: 1,
          episodes: episodes
        }
      ]
    }
  end

  defp episode(id, number, content_url, name) do
    %{id: id, episode_number: number, content_url: content_url, name: name}
  end

  defp movie_series(movies) do
    %{type: :movie_series, id: "series-1", movies: movies}
  end

  # `MovieOrder.sort_movies/1` orders by release date then position, so the
  # fixture has to carry `:date_published` — a movie row without it is not
  # a shape the projection ever produces.
  defp movie(id, name, content_url, position, date_published) do
    %{
      id: id,
      name: name,
      content_url: content_url,
      position: position,
      date_published: date_published
    }
  end

  describe "identity/2" do
    test "a movie is its own id, whatever leaf is named" do
      entity = %{type: :movie, id: "movie-1"}

      assert PlayableFks.identity(entity, "movie-1") == %{movie_id: "movie-1"}
      assert PlayableFks.identity(entity, nil) == %{movie_id: "movie-1"}
    end

    test "a video object is its own id" do
      entity = %{type: :video_object, id: "video-1"}

      assert PlayableFks.identity(entity, "video-1") == %{video_object_id: "video-1"}
    end

    test "a tv series answers the episode it holds, with its numbers and name" do
      entity =
        tv_series([
          episode("ep-1", 1, "/media/s01e01.mkv", "Pilot"),
          episode("ep-2", 2, "/media/s01e02.mkv", "Second")
        ])

      assert PlayableFks.identity(entity, "ep-2") == %{
               episode_id: "ep-2",
               season_number: 1,
               episode_number: 2,
               episode_count: 1,
               episode_name: "Second"
             }
    end

    test "an episode inside another item's range answers that item" do
      range = %{range_first_episode_id: "ep-1", range_episode_count: 2}

      entity =
        tv_series([
          Map.merge(episode("ep-1", 1, "/media/s01e01-e02.mkv", "The Story (1)"), range),
          Map.merge(episode("ep-2", 2, "/media/s01e01-e02.mkv", "The Story (2)"), range)
        ])

      assert PlayableFks.identity(entity, "ep-2") == %{
               episode_id: "ep-1",
               season_number: 1,
               episode_number: 1,
               episode_count: 2,
               episode_name: "The Story (1) / The Story (2)"
             }
    end

    test "a tv series that does not hold the leaf with a file answers nothing" do
      entity =
        tv_series([episode("ep-1", 1, "/media/s01e01.mkv", "Pilot"), episode("ep-2", 2, nil, "Second")])

      assert PlayableFks.identity(entity, "ep-absent") == %{}
      assert PlayableFks.identity(entity, "ep-2") == %{}
    end

    test "a tv series with no seasons or episodes does not raise" do
      assert PlayableFks.identity(%{type: :tv_series, id: "s", seasons: nil}, "ep-1") == %{}

      assert PlayableFks.identity(
               %{type: :tv_series, id: "s", seasons: [%{season_number: 1, episodes: nil}]},
               "ep-1"
             ) == %{}
    end

    test "a movie series answers the movie it holds — season zero marks a flat list" do
      entity =
        movie_series([
          movie("movie-1", "First", "/media/first.mkv", 1, ~D[2001-01-01]),
          movie("movie-2", "Second", "/media/second.mkv", 2, ~D[2002-01-01])
        ])

      assert %{movie_id: "movie-2", season_number: 0, episode_number: ordinal, episode_name: "Second"} =
               PlayableFks.identity(entity, "movie-2")

      assert is_integer(ordinal)
    end

    test "a movie series that does not hold the leaf answers nothing" do
      entity = movie_series([movie("movie-1", "First", "/media/first.mkv", 1, ~D[2001-01-01])])

      assert PlayableFks.identity(entity, "movie-absent") == %{}
    end

    test "an unrecognised entity type answers nothing" do
      assert PlayableFks.identity(%{type: :something_new, id: "x"}, "leaf-1") == %{}
      assert PlayableFks.identity(%{}, nil) == %{}
    end
  end
end
