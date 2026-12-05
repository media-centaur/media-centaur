defmodule MediaCentaurWeb.Storybook.Settings.SettingsSelect do
  use PhoenixStorybook.Story, :component

  def function, do: &MediaCentaurWeb.Components.Settings.settings_select/1
  def render_source, do: :function

  @follow [
    {"added", "Only people I add"},
    {"members", "Everyone on this relay"}
  ]

  def variations do
    [
      %Variation{
        id: :follow_rule,
        description: "The bare select, as a field of a submit form: a relay's follow rule.",
        attributes: %{
          name: "follow",
          options: @follow,
          selected: "added",
          aria_label: "Who to follow"
        }
      },
      %Variation{
        id: :second_selected,
        description: "The second option chosen.",
        attributes: %{
          name: "follow",
          options: @follow,
          selected: "members",
          aria_label: "Who to follow"
        }
      },
      %Variation{
        id: :grouped,
        description:
          "A long list in sections: one leading option, then a show's episodes under a heading per season, filling a fixed-width column.",
        attributes: %{
          name: "target",
          options: [{"skip", "Choose an episode"}],
          groups: [
            {"Specials", [{"0-1", "Special 1 — Sample Special"}]},
            {"Season 1",
             [
               {"1-1", "S1 E1 — Sample Episode (has a file)"},
               {"1-2", "S1 E2 — Another Episode"}
             ]}
          ],
          selected: "1-2",
          aria_label: "Episode",
          class: "w-full"
        }
      }
    ]
  end
end
