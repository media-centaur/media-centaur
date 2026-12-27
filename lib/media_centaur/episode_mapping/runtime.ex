defmodule MediaCentaur.EpisodeMapping.Runtime do
  @moduledoc """
  Judges a file's **duration** (its playing time, from the probe) against
  a **runtime** (TMDB's length of an episode or a film).

  Two callers ask `verdict/2`, with one band. Episode placement
  (`EpisodeMapping.Engine`) asks whether a file can be the episode it is
  placed on. `Pipeline.Stages.Search` asks whether a file can be the film
  it matched: a video a fraction of a film's length is not that film.

  Runtime is a veto, never a proposal: many episodes share a runtime, so
  a duration cannot name an episode, but a duration far from an episode's
  runtime says the file is not that episode. The band is wide on purpose.
  TMDB often lists the broadcast slot (30 minutes for an episode that
  runs 22), and a whole season is then uniformly short of its runtime;
  a file placed on the wrong episode is typically half or double the
  length (a special numbered as an episode, a double-length finale).

  Inside the band the verdict is `:silent`, not agreement: a file one
  episode late in a season of equal-length episodes fits every node.
  """

  alias MediaCentaur.EpisodeMapping.{Placement, SpineNode}

  @shortest 0.6
  @longest 1.5

  @type verdict :: :silent | :contradicts

  @doc """
  `:contradicts` when `duration_seconds` is under 60% or over 150% of
  `runtime_seconds`; `:silent` inside the band, and when either is
  unknown.
  """
  @spec verdict(integer() | nil, integer() | nil) :: verdict()
  def verdict(duration_seconds, runtime_seconds)
      when is_integer(duration_seconds) and is_integer(runtime_seconds) and runtime_seconds > 0 do
    ratio = duration_seconds / runtime_seconds
    if ratio < @shortest or ratio > @longest, do: :contradicts, else: :silent
  end

  def verdict(_duration_seconds, _runtime_seconds), do: :silent

  @doc """
  The runtime a file at `position` is judged against: the runtimes of the
  episodes it covers, together. nil when any of them is not on the spine
  or has no runtime.
  """
  @spec expected([SpineNode.t()], Placement.position()) :: integer() | nil
  def expected(spine, position) do
    runtimes = for node <- Placement.nodes(spine, position) || [], do: node.runtime_seconds
    if runtimes != [] and Enum.all?(runtimes, &is_integer/1), do: Enum.sum(runtimes)
  end
end
