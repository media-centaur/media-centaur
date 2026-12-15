defmodule MediaCentaur.EpisodeMapping.AwaitingFile do
  @moduledoc """
  A file diverted out of ingest because its name does not resolve to a
  position on TMDB's list: a season TMDB does not list (the
  cour/absolute-numbering case), no season or episode at all, or an
  episode number with no season that runs past the end of a one-season
  show (a release numbering its specials after the last episode).
  Rather than fabricate a phantom season to hold it, the pipeline parks the
  file here and the show-scoped mapping review reconciles it onto the
  canonical spine.

  A row can also be about a file the library already has linked under
  the same show: a link `EpisodeMapping.rejudge/1` found does not hold up
  (pending), or one a person chose to keep (dismissed). No column says
  which kind a row is; the library's link does.

  This is the **second review dimension** — identity (`Review.PendingFile`,
  "which show?") is already settled upstream, so this record trusts
  `tmdb_id` and only carries the artifact's **claims** (`claimed_season/
  episode/title`) for the engine to interpret. It is the durable divert
  target; proposals and confidence are re-derived each run, never stored.
  """

  use Ecto.Schema

  import Ecto.Changeset

  @primary_key {:id, Ecto.UUID, autogenerate: true}
  @foreign_key_type Ecto.UUID
  @timestamps_opts [type: :utc_datetime]

  schema "episode_mapping_awaiting_files" do
    field :file_path, :string
    field :media_dir, :string

    # Identity (settled upstream by the search stage's confidence gate).
    field :tmdb_id, :integer
    field :series_title, :string

    # The artifact's untrusted claims about itself.
    field :claimed_season, :integer
    field :claimed_episode, :integer
    field :claimed_title, :string
    field :claimed_year, :integer

    # A confirmed file is linked and its row deleted, so a row is either
    # awaiting a decision or dismissed by a person (for a linked file:
    # kept where it is).
    field :status, Ecto.Enum, values: [:pending, :dismissed], default: :pending

    timestamps()
  end

  @type t :: %__MODULE__{}

  @doc "Undoes a dismissal: the file awaits a decision again."
  def restore_changeset(%__MODULE__{status: :dismissed} = awaiting_file),
    do: change(awaiting_file, status: :pending)

  def restore_changeset(%__MODULE__{} = awaiting_file),
    do: awaiting_file |> change() |> add_error(:status, "must be dismissed")

  @doc "Changeset for parking a freshly diverted file."
  def changeset(awaiting_file, attrs) do
    awaiting_file
    |> cast(attrs, [
      :file_path,
      :media_dir,
      :tmdb_id,
      :series_title,
      :claimed_season,
      :claimed_episode,
      :claimed_title,
      :claimed_year,
      :status
    ])
    |> validate_required([:file_path, :media_dir, :tmdb_id])
    |> unique_constraint(:file_path)
  end
end
