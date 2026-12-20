defmodule MediaCentaur.Review.PendingFile do
  @moduledoc """
  A file awaiting human review before library ingestion.

  Created when the pipeline's Search stage returns `{:needs_review, payload}`
  (low confidence or no TMDB match). Stores everything the reviewer needs to
  make a decision — parsed file info, best TMDB match, and all scored candidates.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @type t :: %__MODULE__{}

  @primary_key {:id, Ecto.UUID, autogenerate: true}
  @foreign_key_type Ecto.UUID
  @timestamps_opts [type: :utc_datetime]

  schema "review_pending_files" do
    # File info
    field :file_path, :string
    field :media_directory, :string

    # Parsed info (from Parser.Result)
    field :parsed_title, :string
    field :parsed_year, :integer
    field :parsed_type, :string
    field :parsed_season, :integer
    field :parsed_episode, :integer

    # Best TMDB match (from Search stage)
    field :tmdb_id, :integer
    field :tmdb_type, :string
    field :confidence, :float
    field :match_title, :string
    field :match_year, :string
    field :match_poster_path, :string

    # The title a grab of ours asked for, when the match contradicts it
    # (`Pipeline.Stages.Search`); the row's reason names it.
    field :wanted_title, :string

    # The file's playing time and the matched film's runtime, in seconds,
    # when the file is far from the film's length
    # (`Pipeline.Stages.Search`); the row's reason gives both.
    field :file_duration_seconds, :integer
    field :match_runtime_seconds, :integer

    # All scored candidates (JSON array of maps)
    field :candidates, {:array, :map}

    # Error if search failed
    field :error_message, :string

    # Workflow status
    field :status, Ecto.Enum, values: [:pending, :approved, :dismissed], default: :pending

    timestamps()
  end

  # What contradicts the row's match. A fresh answer — discovery running
  # again, a person's match — replaces it, so every changeset that takes
  # one clears these together.
  @evidence_fields [:wanted_title, :file_duration_seconds, :match_runtime_seconds]

  @parsed_fields [:parsed_title, :parsed_year, :parsed_type, :parsed_season, :parsed_episode]

  @create_fields [
    :file_path,
    :media_directory,
    :parsed_title,
    :parsed_year,
    :parsed_type,
    :parsed_season,
    :parsed_episode,
    :tmdb_id,
    :tmdb_type,
    :confidence,
    :match_title,
    :match_year,
    :match_poster_path,
    :candidates,
    :error_message
    | @evidence_fields
  ]

  @doc """
  The parsed columns of a pending file, from a `Parser.Result`: the title
  and year the file is looked up under (`Parser.search_params/1`), its
  parsed type and its season/episode numbers.
  """
  @spec parsed_attrs(MediaCentaur.Parser.Result.t()) :: map()
  def parsed_attrs(%MediaCentaur.Parser.Result{} = parsed) do
    {title, year} = MediaCentaur.Parser.search_params(parsed)

    %{
      parsed_title: title,
      parsed_year: year,
      parsed_type: Atom.to_string(parsed.type),
      parsed_season: parsed.season,
      parsed_episode: parsed.episode
    }
  end

  def create_changeset(attrs) do
    %__MODULE__{}
    |> cast(attrs, @create_fields)
    |> validate_required([:file_path])
  end

  # Approval sends the match to Import, so it needs an identity. It is also
  # the retry of an item the library returned, so the reason it came back
  # with no longer describes it. A position is not Review's to decide: a
  # series file without one goes on to the episode-mapping queue.
  def approve_changeset(pending_file) do
    pending_file
    |> change()
    |> validate_required([:tmdb_id, :tmdb_type])
    |> validate_status(:pending)
    |> put_change(:status, :approved)
    |> put_change(:error_message, nil)
  end

  @doc "Undoes a dismissal, keeping the match the file had."
  def restore_changeset(pending_file) do
    pending_file
    |> change()
    |> validate_status(:dismissed)
    |> put_change(:status, :pending)
  end

  def dismiss_changeset(pending_file) do
    pending_file
    |> change()
    |> validate_status(:pending)
    |> put_change(:status, :dismissed)
  end

  @doc """
  Returns a terminal row to `:pending` with freshly parsed columns.

  Deliberately unguarded by `validate_status/2`: the point is to reopen
  a row that is `:approved` or `:dismissed`. `file_path` is unique, so a
  path that has been decided before cannot get a second row — reopening
  the one that exists is the only way to put it back in the queue.

  Clears the previous match so the reviewer decides again rather than
  seeing a stale candidate presented as current.
  """
  def reopen_changeset(pending_file, attrs) do
    pending_file
    |> cast(attrs, @create_fields)
    |> put_change(:status, :pending)
    |> put_change(:candidates, [])
    |> put_change(:error_message, nil)
    |> validate_required([:file_path])
  end

  @doc """
  Returns an item to `:pending` because its file was not linked, with the
  reason the reviewer reads. Unlike `reopen_changeset/2` it keeps the
  match: the reviewer sees what they chose and why it did not work.
  """
  def unlinked_changeset(pending_file, message) do
    change(pending_file, status: :pending, error_message: message)
  end

  @doc """
  A person matched the item to a title: the match is set and the item is
  approved in one step. Clears the candidates and any old reason, a grab
  conflict included: the person's match answers it.
  """
  def match_changeset(pending_file, attrs) do
    pending_file
    |> cast(attrs, [:tmdb_id, :tmdb_type, :confidence, :match_title, :match_year, :match_poster_path])
    |> put_change(:candidates, [])
    |> clear_evidence()
    |> approve_changeset()
  end

  @doc """
  Discovery ran again on a waiting item: it takes the fresh parse, and the
  fresh best guess unless it is a not-added item, whose match a person
  chose and whose reason the reader still needs.
  """
  def rediscovered_changeset(%__MODULE__{error_message: nil} = pending_file, attrs) do
    pending_file
    |> change()
    |> clear_evidence()
    |> cast(
      Map.put_new(attrs, :candidates, []),
      @create_fields -- [:file_path, :media_directory, :error_message]
    )
    |> validate_status(:pending)
  end

  def rediscovered_changeset(pending_file, attrs) do
    pending_file
    |> cast(attrs, @parsed_fields)
    |> validate_status(:pending)
  end

  defp clear_evidence(changeset), do: Enum.reduce(@evidence_fields, changeset, &put_change(&2, &1, nil))

  defp validate_status(changeset, expected) do
    current = get_field(changeset, :status)

    if current == expected do
      changeset
    else
      add_error(changeset, :status, "must be #{expected}, got #{current}")
    end
  end
end
