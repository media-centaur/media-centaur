defmodule MediaCentaur.Library.PlayableItem do
  @moduledoc """
  The user-visible playable leaf — the thing pressed Play on. One container
  (`Movie` / `Episode` / `VideoObject`) can host multiple PlayableItems for
  director's cuts or other version variants.

  ## An episode's item covers an episode range

  A playable item of an episode covers a run of consecutive episodes of
  one season (ADR-087): `container_id` names the first and
  `episode_count` says how many, 1 for the ordinary case. A two-part
  story delivered as one file is one item of count 2 on the first part.
  Files, progress and the watched mark belong to the item, so nothing
  about a covered episode is stored a second time.

  Which items cover which episodes is `MediaCentaur.Library.EpisodeCoverage`,
  and anything asked from an episode's side reads it. `container_id` on
  its own is read only from the item's side: to climb to the item's
  season and series, and as the start of its range.

  ## Fields

    * `container_type` / `container_id` — discriminator pair identifying the
      owning entity (see *Discriminator design* below).
    * `position` — 1-based ordering within the container; combined with
      `(container_type, container_id)` it is unique (DB-enforced) so that
      multiple version-variants don't collide.
    * `episode_count` — how many episodes the item covers, from its
      container on. Always 1 for a movie or a video object.
    * `duration_seconds` — playback duration of this specific leaf.
    * `name` — the version label (e.g. `"Director's Cut"`, `"Part 2"`); `nil`
      for the canonical/sole leaf of a container.

  ## Discriminator design

  The container is identified by a `(container_type, container_id)` pair
  rather than three nullable per-type foreign keys. This is the cross-cutting
  polymorphism decision from the Library Schema v2 campaign (2026-05-15):
  adding a new container type means one new enum value rather than one new
  nullable FK column on every supporting table.

  The tradeoff is no DB-level FK enforcement on `container_id`. Integrity is
  enforced at the write seam (`MediaCentaur.Library.Inbound` and the
  `Library` context's `create_playable_item/1`); orphan rows would only
  appear if writes skip the boundary.

  See ADR-047 (PlayableItem reification) for the rationale and target shape.
  """

  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, Ecto.UUID, autogenerate: true}
  @foreign_key_type Ecto.UUID
  @timestamps_opts [type: :utc_datetime]

  @type container_type :: :movie | :episode | :video_object

  @type t :: %__MODULE__{
          id: Ecto.UUID.t() | nil,
          container_type: container_type() | nil,
          container_id: Ecto.UUID.t() | nil,
          position: integer() | nil,
          episode_count: pos_integer(),
          duration_seconds: integer() | nil,
          name: String.t() | nil,
          inserted_at: DateTime.t() | nil,
          updated_at: DateTime.t() | nil
        }

  schema "library_playable_items" do
    field :container_type, Ecto.Enum, values: [:movie, :episode, :video_object]
    field :container_id, Ecto.UUID
    field :position, :integer
    field :episode_count, :integer, default: 1
    field :duration_seconds, :integer
    field :name, :string

    has_many :watched_files, MediaCentaur.Library.WatchedFile

    timestamps()
  end

  @doc """
  Builds the canonical insert changeset. Validates the discriminator pair
  `(container_type, container_id)`; `position`, `duration_seconds`, and
  `name` are optional version-label fields. `episode_count` is at least
  1, and above 1 only for an episode.
  """
  @spec create_changeset(map()) :: Ecto.Changeset.t()
  def create_changeset(attrs) do
    %__MODULE__{}
    |> cast(attrs, [:container_type, :container_id, :position, :episode_count, :duration_seconds, :name])
    |> validate_required([:container_type, :container_id])
    |> validate_number(:episode_count, greater_than_or_equal_to: 1)
    |> validate_range_is_of_episodes()
    # The SQLite Ecto adapter doesn't propagate the index name from the
    # constraint error; it synthesises `<table>_<col1>_<col2>_..._index`
    # from the offending columns. We declare the constraint by its
    # default Ecto-derived name so the violation surfaces as a changeset
    # error (enabling race-loss recovery in Task B/G) rather than as
    # `Ecto.ConstraintError`. See `MediaCentaur.Library.ExternalId` for
    # the same pattern.
    |> unique_constraint([:container_type, :container_id, :position])
  end

  defp validate_range_is_of_episodes(changeset) do
    if get_field(changeset, :container_type) != :episode and get_field(changeset, :episode_count) != 1 do
      add_error(changeset, :episode_count, "only an episode's item covers more than one")
    else
      changeset
    end
  end
end
