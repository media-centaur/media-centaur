defmodule MediaCentaur.Library.FileMediaInfo do
  @moduledoc """
  Technical metadata probed out of one media file (`Library.MediaProbe`),
  keyed by its `FilePresence` row (cascade-deleted with it).

  The values inform the More-info pane, and two of them are evidence
  (ADR-085): `height` orders an item's files
  (`Library.Files.by_playing_order/1`) and `duration_seconds` is weighed
  against an episode's runtime when a file is placed
  (`EpisodeMapping.Runtime`). Neither reader fails on a missing row. The
  *container title* stays display-only: a file whose title contradicts
  its filename (a renamed fake release) is visible at a glance, and
  nothing judges on it.

  Derived data per ADR-057: recomputable from the file at any time.
  Written at link time and backfilled by the boot sweep
  (`Library.MediaInfo.probe_missing/0`); a probe failure simply leaves
  no row.
  """

  use Ecto.Schema

  import Ecto.Changeset

  alias MediaCentaur.Library.FilePresence

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  @type t :: %__MODULE__{}

  schema "library_file_media_infos" do
    field :container_title, :string
    field :duration_seconds, :integer
    field :video_codec, :string
    field :width, :integer
    field :height, :integer
    field :audio_summary, :string

    belongs_to :file_presence, FilePresence

    timestamps(type: :utc_datetime)
  end

  @fields [
    :file_presence_id,
    :container_title,
    :duration_seconds,
    :video_codec,
    :width,
    :height,
    :audio_summary
  ]

  def changeset(info, attrs) do
    info
    |> cast(attrs, @fields)
    |> validate_required([:file_presence_id])
    |> unique_constraint(:file_presence_id)
  end
end
