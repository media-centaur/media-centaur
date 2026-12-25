defmodule MediaCentaurWeb.Storybook.Detail.CastPanel do
  use PhoenixStorybook.Story, :component

  alias MediaCentaur.Library.EntityView
  alias MediaCentaur.Library.Person

  def function, do: &MediaCentaurWeb.Components.Detail.CastPanel.cast_panel/1

  @movie_cast Enum.map(0..7, fn index ->
                %Person{
                  name: "Sample Actor #{index}",
                  character: "Sample Role #{index}",
                  tmdb_person_id: 1000 + index,
                  profile_path: nil,
                  order: index
                }
              end)

  @crew [
    %Person{
      tmdb_person_id: 1,
      name: "Sample Director",
      job: "Director",
      department: "Directing",
      profile_path: nil
    },
    %Person{
      tmdb_person_id: 2,
      name: "Sample Writer A",
      job: "Screenplay",
      department: "Writing",
      profile_path: nil
    },
    %Person{
      tmdb_person_id: 3,
      name: "Sample Writer B",
      job: "Story",
      department: "Writing",
      profile_path: nil
    }
  ]

  @movie %EntityView{
    id: "00000000-0000-0000-0000-0000000000a1",
    type: :movie,
    name: "Sample Movie",
    cast: @movie_cast,
    crew: @crew
  }

  # Series cast with appearance counts — enough entries that the second
  # section overflows one page and shows the disclosure.
  @series_cast Enum.map(0..29, fn index ->
                 %Person{
                   name: "Sample Actor #{index}",
                   character: "Sample Role #{index}",
                   tmdb_person_id: 1000 + index,
                   profile_path: nil,
                   order: index,
                   total_episode_count: 60 - index
                 }
               end)

  @tv_series %EntityView{
    id: "00000000-0000-0000-0000-0000000000a2",
    type: :tv_series,
    name: "Sample Series",
    cast: @series_cast,
    crew: [],
    seasons: [
      %{
        season_number: 1,
        episodes: [
          %{
            id: "sample-s01e01",
            episode_number: 1,
            content_url: "/tv/sample/s01e01.mkv",
            # Lead with a few members incl. a low-billed guest, so the
            # partition (not billing order) visibly decides the sections.
            cast_person_ids: [1000, 1002, 1025]
          }
        ]
      }
    ]
  }

  # One file holding both parts of a story: an item covering two episodes.
  @two_part_series %{
    @tv_series
    | seasons: [
        %{
          season_number: 6,
          episodes:
            for {number, ids} <- [{6, [1000, 1002]}, {7, [1000, 1025]}] do
              %{
                id: "sample-s06e0#{number}",
                episode_number: number,
                content_url: "/tv/sample/s06e06-e07.mkv",
                range_first_episode_id: "sample-s06e06",
                range_episode_count: 2,
                cast_person_ids: ids
              }
            end
        }
      ]
  }

  def variations do
    [
      %Variation{
        id: :movie,
        description: "Movie — Directed by / Written by headline above one billing-ordered grid.",
        attributes: %{entity: @movie}
      },
      %Variation{
        id: :movie_no_crew,
        description: "Movie without crew credits — the headline collapses, grid alone.",
        attributes: %{entity: %{@movie | crew: []}}
      },
      %Variation{
        id: :tv_partitioned,
        description:
          "TV series with episode membership — the cast of the episode Play " <>
            "would start leads under its own episode heading (*Season 1, Episode 1*), " <>
            "the rest under *Other episodes* with the Show more disclosure.",
        attributes: %{entity: @tv_series, next_item_id: "sample-s01e01"}
      },
      %Variation{
        id: :tv_episode_range,
        description:
          "Play would start one item covering two episodes — everyone in either " <>
            "leads, under *Season 6, Episodes 6–7*.",
        attributes: %{entity: @two_part_series, next_item_id: "sample-s06e06"}
      },
      %Variation{
        id: :tv_no_membership,
        description:
          "TV series without episode membership data (pre-backfill library) — " <>
            "degrades to a single appearance-ordered list.",
        attributes: %{entity: %{@tv_series | seasons: []}}
      },
      %Variation{
        id: :tv_filtered,
        description:
          "An active filter flattens the sections into one filtered list — " <>
            "filtering searches the whole cast.",
        attributes: %{entity: @tv_series, next_item_id: "sample-s01e01", cast_filter: "Actor 2"}
      },
      %Variation{
        id: :empty_cast,
        description: "No cast at all — the whole panel renders nothing visible.",
        attributes: %{entity: %{@tv_series | cast: [], seasons: []}}
      }
    ]
  end
end
