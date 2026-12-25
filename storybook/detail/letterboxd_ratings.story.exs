defmodule MediaCentaurWeb.Storybook.Detail.LetterboxdRatings do
  @moduledoc """
  A film's ratings from Letterboxd, beside its synopsis on the title
  detail. The box is Letterboxd's live embed, so this story contacts them.
  """

  use PhoenixStorybook.Story, :component

  def function, do: &MediaCentaurWeb.Components.Detail.LetterboxdRatings.letterboxd_ratings/1
  def render_source, do: :function

  def variations do
    [
      %Variation{
        id: :rated,
        description:
          "Night of the Living Dead (1968, public domain): the histogram, " <>
            "the average and their logo. The whole box is one link.",
        attributes: %{tmdb_id: 10_331}
      }
    ]
  end
end
