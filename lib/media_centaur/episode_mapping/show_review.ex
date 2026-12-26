defmodule MediaCentaur.EpisodeMapping.ShowReview do
  @moduledoc """
  Everything the show-scoped mapping review surface needs for one show: the resolved `Resolution` plus the context to
  render and act on it — the awaiting files (so a placement's `artifact_id`
  maps back to a file path to display and link) and the spine (so a
  placement's `{season, episode}` maps to a canonical title).

  `reasons` says why each awaiting file waits (`Engine.reason/0`), keyed
  by file id: the rule that sent it here (`Engine.place/3`), judged now
  against the whole spine. A file that would link today (the spine gained
  its episode since) has no reason.

  `artifacts` holds what each awaiting file claims, as the engine judged
  it, keyed by file id.

  `linked` holds the files the library already has linked (flagged
  links, `EpisodeMapping.rejudge/1`): file id to the
  position it is on now.

  `EpisodeMapping.resolve_show/2` gathers the inputs (queue, spine,
  durations) and `assemble/2` derives the rest; purely a read model,
  never persisted.
  """

  alias MediaCentaur.EpisodeMapping.{Artifact, AwaitingFile, Engine, Placement, Resolution, SpineNode}

  @enforce_keys [:tmdb_id, :awaiting_files, :spine, :resolution]
  defstruct [
    :tmdb_id,
    :series_title,
    :tv_series_id,
    :awaiting_files,
    :spine,
    :resolution,
    artifacts: %{},
    reasons: %{},
    linked: %{}
  ]

  @type t :: %__MODULE__{
          tmdb_id: integer(),
          series_title: String.t() | nil,
          tv_series_id: Ecto.UUID.t() | nil,
          awaiting_files: [AwaitingFile.t()],
          spine: [SpineNode.t()],
          resolution: Resolution.t(),
          artifacts: %{Ecto.UUID.t() => Artifact.t()},
          reasons: %{Ecto.UUID.t() => Engine.reason()},
          linked: %{Ecto.UUID.t() => Placement.position()}
        }

  @doc """
  The review of one show from what was read for it. `inputs` carries
  `:tmdb_id`, `:awaiting_files` and `:spine`, and optionally
  `:series_title`, `:tv_series_id`, `:linked` and `:durations` (each
  file's playing time in seconds, by path). `opts[:pinned]` goes to `Engine.resolve/3`.
  Pure.
  """
  @spec assemble(map(), keyword()) :: t()
  def assemble(%{tmdb_id: tmdb_id, awaiting_files: awaiting, spine: spine} = inputs, opts \\ []) do
    durations = Map.get(inputs, :durations, %{})
    artifacts = Enum.map(awaiting, &Artifact.from_awaiting(&1, durations[&1.file_path]))

    %__MODULE__{
      tmdb_id: tmdb_id,
      series_title: inputs[:series_title],
      tv_series_id: inputs[:tv_series_id],
      awaiting_files: awaiting,
      spine: spine,
      resolution: Engine.resolve(spine, artifacts, opts),
      artifacts: Map.new(artifacts, &{&1.id, &1}),
      reasons: reasons(spine, artifacts),
      linked: Map.get(inputs, :linked, %{})
    }
  end

  defp reasons(spine, artifacts) do
    season_count = spine |> Enum.reject(&(&1.season == 0)) |> Enum.uniq_by(& &1.season) |> length()

    for artifact <- artifacts,
        {:queue, reason} <- [Engine.place(spine, artifact, season_count)],
        into: %{},
        do: {artifact.id, reason}
  end
end
