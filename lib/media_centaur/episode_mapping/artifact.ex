defmodule MediaCentaur.EpisodeMapping.Artifact do
  @moduledoc """
  A thing to be placed on the canonical spine — a file (and, once
  acquisition converges, a release candidate). It carries **claims**: the
  season/episode/title it asserts *about itself*. A claim is evidence,
  not truth — `claimed_season: 2` is what a release named the cour, never
  proof of which canonical episode the artifact is. Models read claims as
  ordering/corroboration; the canonical target is decided by
  the engine, not by the claim.

  `duration_seconds` is the file's playing time from the probe, when it
  has one. It is evidence of another kind: measured, not claimed
  (`EpisodeMapping.Runtime`).

  `claimed_last_episode` is set for a name that gives an episode range
  (`S01E05-06`): one file holding several episodes. The file is placed
  on all of them, and its length is judged against them together.
  """

  alias MediaCentaur.EpisodeMapping.AwaitingFile
  alias MediaCentaur.Parser

  @enforce_keys [:id]
  defstruct [
    :id,
    :claimed_season,
    :claimed_episode,
    :claimed_last_episode,
    :claimed_title,
    :claimed_year,
    :duration_seconds
  ]

  @type t :: %__MODULE__{
          id: String.t(),
          claimed_season: integer() | nil,
          claimed_episode: integer() | nil,
          claimed_last_episode: integer() | nil,
          claimed_title: String.t() | nil,
          claimed_year: integer() | nil,
          duration_seconds: integer() | nil
        }

  @doc "A file's artifact from its parsed name and its playing time. Its id is its path."
  @spec from_name(Parser.Result.t(), integer() | nil) :: t()
  def from_name(%Parser.Result{} = parsed, duration_seconds) do
    %__MODULE__{
      id: parsed.file_path,
      claimed_season: parsed.season,
      claimed_episode: parsed.episode,
      claimed_last_episode: parsed.last_episode,
      claimed_title: parsed.episode_title,
      claimed_year: parsed.year,
      duration_seconds: duration_seconds
    }
  end

  @doc """
  A queued file's artifact: the claims its row holds, with the last
  episode of a range read from its name again (the row does not store
  it). Its id is the row's.
  """
  @spec from_awaiting(AwaitingFile.t(), integer() | nil) :: t()
  def from_awaiting(%AwaitingFile{} = file, duration_seconds) do
    %__MODULE__{
      id: file.id,
      claimed_season: file.claimed_season,
      claimed_episode: file.claimed_episode,
      claimed_last_episode: Parser.parse(file.file_path).last_episode,
      claimed_title: file.claimed_title,
      claimed_year: file.claimed_year,
      duration_seconds: duration_seconds
    }
  end

  @doc "How many episodes the file's name says it holds: 1 unless it gives a range."
  @spec episode_count(t()) :: pos_integer()
  def episode_count(%__MODULE__{claimed_episode: first, claimed_last_episode: last})
      when is_integer(first) and is_integer(last) and last > first, do: last - first + 1

  def episode_count(%__MODULE__{}), do: 1
end
