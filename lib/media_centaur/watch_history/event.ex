defmodule MediaCentaur.WatchHistory.Event do
  @moduledoc """
  One movie, episode or extra finished. Append-only: a completion (a
  playback finish, or Mark watched on an unmarked item) creates one row,
  or one per episode when the file covers an episode range. Finishing an
  item again creates new rows. Each event is one
  profile's completion (ADR-078); removing the profile removes its events.

  `duration_seconds` is the time this event stands for: the file's length,
  shared equally among the episodes it covers, so the sum over a history is
  the time watched.

  FKs are nilify_all so history survives entity deletion. `title` is denormalized
  for the same reason — display remains meaningful after an entity is removed.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, Ecto.UUID, autogenerate: true}
  @foreign_key_type Ecto.UUID
  @timestamps_opts [type: :utc_datetime_usec]

  @type t :: %__MODULE__{}

  schema "watch_history_events" do
    field :profile_id, Ecto.UUID
    field :entity_type, Ecto.Enum, values: [:movie, :episode, :video_object]
    field :title, :string
    field :duration_seconds, :float
    field :completed_at, :utc_datetime_usec

    belongs_to :movie, MediaCentaur.Library.Movie
    belongs_to :episode, MediaCentaur.Library.Episode
    belongs_to :video_object, MediaCentaur.Library.VideoObject

    timestamps()
  end

  def create_changeset(attrs) do
    %__MODULE__{}
    |> cast(attrs, [
      :profile_id,
      :entity_type,
      :title,
      :duration_seconds,
      :completed_at,
      :movie_id,
      :episode_id,
      :video_object_id
    ])
    |> validate_required([:profile_id, :entity_type, :title, :duration_seconds, :completed_at])
  end
end
