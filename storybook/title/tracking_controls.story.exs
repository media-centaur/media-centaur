defmodule MediaCentaurWeb.Storybook.Title.TrackingControls do
  @moduledoc """
  The rows a listed title the library does not hold shows beneath its
  details (UIDR-042): Track release dates and Auto-grab, over the one
  record. A title not on the list offers Ignore — the bookmark in the
  action strip lists it; an ignored one shows the line saying the Feed
  hides it beside Stop ignoring. Auto-grab holds the Track row on; a
  movie that is out has only Auto-grab. An owned title draws no block:
  its switches are the Watchlist page's.
  """
  use PhoenixStorybook.Story, :component

  def function, do: &MediaCentaurWeb.Components.Title.TrackingControls.tracking_controls/1

  defp base(overrides) do
    Map.merge(
      %{
        id: "tracking-controls-story",
        ref: "tv_series-1399",
        rung: :list,
        media_type: :tv_series,
        release_ahead?: true,
        approval_policy: "review",
        acquisition?: true
      },
      overrides
    )
  end

  def variations do
    [
      %Variation{
        id: :not_listed,
        description:
          "A title with no record the library does not hold: Ignore, which hides it from " <>
            "the Feed and Search (UIDR-039 rule 5, amended 2026-11-01) — listing is the " <>
            "bookmark's act.",
        attributes: base(%{rung: nil})
      },
      %Variation{
        id: :not_listed_owned,
        description:
          "A title with no record the library holds: nothing — an owned title is never offered Ignore.",
        attributes: base(%{rung: nil, owned?: true})
      },
      %Variation{
        id: :ignored,
        description:
          "An ignored title: the line that says the Feed and Search are hiding it, and " <>
            "Stop ignoring, which sets it Off.",
        attributes: base(%{rung: :ignored})
      },
      %VariationGroup{
        id: :unlisted_form,
        description:
          "What a title off the list shows, by surface (`unlisted`): `:ignore` on the title " <>
            "detail, where the bookmark lists it; `:controls` on the plan modal's empty board, " <>
            "where the person asked for the title and either switch lists it.",
        variations:
          for unlisted <- [:ignore, :controls] do
            %Variation{id: unlisted, attributes: base(%{rung: nil, unlisted: unlisted})}
          end
      },
      %VariationGroup{
        id: :series_by_rung,
        description: "A listed series at each rung: both rows; at Grab the Track row is held on.",
        variations:
          for rung <- [:list, :follow, :grab] do
            %Variation{id: rung, attributes: base(%{rung: rung})}
          end
      },
      %VariationGroup{
        id: :movie_by_rung,
        description: "A listed movie with a release ahead, at each rung.",
        variations:
          for rung <- [:list, :follow, :grab] do
            %Variation{id: rung, attributes: base(%{rung: rung, media_type: :movie, ref: "movie-550"})}
          end
      },
      %Variation{
        id: :movie_out,
        description:
          "A movie that is out: nothing left to track, so Auto-grab alone — it keeps " <>
            "searching until a release exists.",
        attributes: base(%{media_type: :movie, ref: "movie-550", release_ahead?: false})
      },
      %Variation{
        id: :automatic,
        description:
          "Under an automatic approval policy (auto-select planning) the Auto-grab line " <>
            "says it downloads without asking.",
        attributes: base(%{rung: :grab, approval_policy: "automatic"})
      },
      %Variation{
        id: :acquisition_missing,
        description:
          "No indexer or download client yet: the rows stay, and the note says auto-grab " <>
            "downloads nothing until one is set up.",
        attributes: base(%{rung: :grab, acquisition?: false})
      },
      %Variation{
        id: :search_and_download_off,
        description: "The downloads feature is off: Auto-grab is not offered.",
        attributes: base(%{rung: :follow, acquisition?: false, auto_grab?: false})
      },
      %Variation{
        id: :search_and_download_off_at_grab,
        description:
          "The feature is off and the title is already at Auto-grab: the row stays so it can be " <>
            "stepped down, and the note says why nothing downloads.",
        attributes: base(%{rung: :grab, acquisition?: false, auto_grab?: false})
      }
    ]
  end
end
