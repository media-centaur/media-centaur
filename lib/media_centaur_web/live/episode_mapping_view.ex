defmodule MediaCentaurWeb.EpisodeMappingView do
  @moduledoc """
  Pure view logic for the episode-mapping review surface ([ADR-030]) — the
  LiveView stays thin wiring and these functions are unit-tested without a
  socket. Operates on `EpisodeMapping` read structs (`ShowReview`,
  `Resolution`, `SpineNode`, `AwaitingFile`).

  The picker is a native select: `skip_option/0` first, then
  `episode_groups/1`, the episodes under a heading per season. `reason/1`
  is the sentence above the files saying why they wait.

  The `<select>` value encoding is `"season-episode"` (e.g. `"1-29"`), with
  the sentinel `"skip"` meaning "leave this file unmapped". `included_targets/1`
  turns the select state back into the `%{id => {season, episode}}` map
  `EpisodeMapping.confirm/2` expects, dropping skips (that *is* partial-accept).
  """

  alias MediaCentaur.EpisodeMapping.{Resolution, ShowReview, SpineNode}

  @skip "skip"

  @doc "The skip sentinel — leave a file unmapped."
  def skip, do: @skip

  def encode_node(%{season: season, episode: episode}), do: "#{season}-#{episode}"
  def encode_node({season, episode}), do: "#{season}-#{episode}"

  def decode_node(@skip), do: :skip

  def decode_node(value) when is_binary(value) do
    [season, episode] = String.split(value, "-")
    {String.to_integer(season), String.to_integer(episode)}
  end

  @doc "Seeds the per-file select values from the engine's recommendation."
  def initial_targets(%Resolution{recommended: nil}), do: %{}

  def initial_targets(%Resolution{recommended: %{placements: placements}}) do
    Map.new(placements, &{&1.artifact_id, encode_node(&1)})
  end

  @doc "Per-file select values from an interpretation's placements (adopting an alternative)."
  def targets_from_placements(placements) do
    Map.new(placements, &{&1.artifact_id, encode_node(&1)})
  end

  @doc "The picker's option for no choice yet (`settings_select/1`'s `options`)."
  def skip_option, do: {@skip, "Choose an episode"}

  @doc """
  The picker's episodes as `settings_select/1` `groups`: one group per
  season in order, the specials (season 0) first under their own heading,
  each `{heading, [{value, label}]}`.
  """
  def episode_groups(spine) do
    spine
    |> Enum.sort_by(&{&1.season, &1.episode})
    |> Enum.chunk_by(& &1.season)
    |> Enum.map(fn [%{season: season} | _rest] = nodes ->
      {season_heading(season), Enum.map(nodes, &{encode_node(&1), option_label(&1)})}
    end)
  end

  defp season_heading(0), do: "Specials"
  defp season_heading(season), do: "Season #{season}"

  @doc """
  One episode's option label. It names the season as well as the episode,
  because a closed picker shows the label without its group heading, and
  says when the library already has a file there.
  """
  def option_label(%SpineNode{} = node) do
    Enum.join([position_label(node), title_suffix(node.title), present_suffix(node.present?)])
  end

  defp position_label(%{season: 0, episode: episode}), do: "Special #{episode}"
  defp position_label(%{season: season, episode: episode}), do: "S#{season} E#{episode}"

  defp title_suffix(title) when title in [nil, ""], do: ""
  defp title_suffix(title), do: " — " <> title

  defp present_suffix(true), do: " (has a file)"
  defp present_suffix(_absent), do: ""

  def target_value(targets, artifact_id), do: Map.get(targets, artifact_id, @skip)

  @doc "Turns the select state into confirm/2's target map, dropping skipped files."
  def included_targets(targets) do
    targets
    |> Enum.reject(fn {_id, value} -> value == @skip end)
    |> Map.new(fn {id, value} -> {id, decode_node(value)} end)
  end

  @doc "Whether any file has an episode chosen — what Confirm matches needs."
  def any_chosen?(targets), do: included_targets(targets) != %{}

  def confidence_pct(nil), do: nil
  def confidence_pct(confidence) when is_float(confidence), do: "#{round(confidence * 100)}%"

  def humanize_model(:gap_fill), do: "Fills the gap, in order"
  def humanize_model(:title_match), do: "Episode titles"
  def humanize_model(:shift), do: "Numbered ahead of or behind the list"
  def humanize_model(:year_in_title), do: "Year in the episode title"
  def humanize_model(:air_date_year), do: "Year it aired"
  def humanize_model(:recommended), do: "Recommended"
  def humanize_model(other), do: other |> to_string() |> String.replace("_", " ")

  @doc """
  One row per awaiting file: its file name and path, what its name says,
  what contradicts that (when its episode exists and something says the
  file is not it), where the library has it now (a flagged link), and
  its current target.
  """
  def file_rows(%ShowReview{} = review, targets) do
    Enum.map(review.awaiting_files, fn file ->
      %{
        id: file.id,
        file_name: Path.basename(file.file_path),
        file_path: file.file_path,
        claimed: claimed_label(file),
        contradiction: contradiction_sentence(review.reasons[file.id]),
        linked: linked_label(review.linked[file.id]),
        target_value: target_value(targets, file.id)
      }
    end)
  end

  defp claimed_label(%{claimed_season: nil, claimed_episode: nil, claimed_year: year})
       when is_integer(year), do: "The name says #{year}"

  defp claimed_label(%{claimed_season: nil, claimed_episode: nil}), do: "The name gives no episode"

  defp claimed_label(%{claimed_season: nil, claimed_episode: episode}),
    do: "The name says episode #{episode}, no season"

  defp claimed_label(%{claimed_season: season, claimed_episode: nil}),
    do: "The name says season #{season}, no episode"

  defp claimed_label(%{claimed_season: season, claimed_episode: episode}),
    do: "The name says season #{season}, episode #{episode}"

  @doc """
  Why a show's files wait here, as one sentence: what their names say
  against the show's episode list. The reasons are the engine's
  (`EpisodeMapping.Engine.reason/0`); this only words them. Nil when the
  files wait for different reasons, or for one that belongs to a single
  file (`file_rows/2` words those on the file's row). A release numbered
  ahead of or behind the list is said in the engine's own sentence
  (`Models.Shift`).
  """
  def reason(%ShowReview{awaiting_files: files, reasons: reasons, resolution: resolution}) do
    case Enum.find(resolution.alternatives, &(&1.model == :shift)) do
      %{rationale: rationale} -> rationale
      nil -> shared_reason_sentence(files, reasons)
    end
  end

  defp shared_reason_sentence(files, reasons) do
    files
    |> Enum.map(&shared_reason(reasons[&1.id]))
    |> Enum.uniq()
    |> case do
      [reason] -> reason_sentence(reason)
      _mixed -> nil
    end
  end

  # Files past the end of a season share a reason whatever their numbers.
  defp shared_reason({:episode_not_listed, season, _episode, count}),
    do: {:past_season_end, season, count}

  defp shared_reason(reason), do: reason

  defp reason_sentence(:no_episode), do: "The file names give no episode number."

  defp reason_sentence(:no_season), do: "The file names give no season, and the show has more than one."

  defp reason_sentence({:past_season_end, season, count}),
    do: "Season #{season} has #{count} episodes, and these file names number past it."

  defp reason_sentence({:season_not_listed, season}), do: "The episode list has no season #{season}."
  defp reason_sentence(_per_file_or_none), do: nil

  defp linked_label(nil), do: nil

  defp linked_label({season, episode}),
    do: "In your library as #{position_label(%{season: season, episode: episode})}."

  @doc """
  The dismiss button's label and its armed label. When every waiting
  file is one the library already has linked, dismissing means keeping
  the links, and the button says so.
  """
  def dismiss_labels(%ShowReview{awaiting_files: files, linked: linked}) do
    if files != [] and Enum.all?(files, &Map.has_key?(linked, &1.id)),
      do: {"Keep as they are", "Press again to keep them"},
      else: {"Dismiss all", "Press again to dismiss all"}
  end

  defp contradiction_sentence({:runtime, duration_seconds, runtime_seconds}),
    do:
      "It runs #{minutes(duration_seconds)} min, and that episode runs #{minutes(runtime_seconds)} min."

  defp contradiction_sentence({:title, season, episode}),
    do: "Its title is the title of #{position_label(%{season: season, episode: episode})}."

  defp contradiction_sentence(_reason), do: nil

  defp minutes(seconds), do: round(seconds / 60)

  @doc "Master-list summaries: one entry per show with pending files, sorted by title."
  def show_summaries(awaiting_files) do
    awaiting_files
    |> Enum.group_by(& &1.tmdb_id)
    |> Enum.map(fn {tmdb_id, files} ->
      %{tmdb_id: tmdb_id, title: show_title(files), count: length(files)}
    end)
    |> Enum.sort_by(& &1.title)
  end

  defp show_title(files), do: Enum.find_value(files, & &1.series_title) || "Unknown show"

  @doc "A show row's count line: how many of its files wait to be mapped."
  def count_label(1), do: "1 file to map"
  def count_label(count), do: "#{count} files to map"
end
