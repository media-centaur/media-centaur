defmodule MediaCentaur.Acquisition.ViewModels.Alternative do
  @moduledoc """
  Display contract for one re-search alternative on the decision card.

  `scope` is what the release contains: the scope its assessment read
  against the show (`Search.Assessment`), or, for a release assessed
  against no show (a typed query), the scope its name alone states
  (`Search.ReleaseCoverage.classify/2` with no season count). A single
  episode needs no label on the card, a pack is shown as one so the user
  knows a pick downloads more than the episode. `suspicious?` marks a release the
  bait check flagged: it is listed, never hidden, so the person choosing
  sees the flag before picking it. `failed_before?` marks one that did not
  work for the episode before, in this download or an earlier one.
  """

  alias MediaCentaur.Acquisition.PickList
  alias MediaCentaur.Search.{Assessment, Quality, ReleaseCoverage, SearchResult}

  @enforce_keys [:guid, :title, :indexer]
  defstruct [
    :guid,
    :title,
    :indexer,
    :quality,
    :size_bytes,
    :seeders,
    :indexer_id,
    :scope,
    suspicious?: false,
    misnumbered?: false,
    failed_before?: false
  ]

  @type t :: %__MODULE__{
          guid: String.t(),
          title: String.t(),
          indexer: String.t(),
          quality: String.t() | nil,
          size_bytes: integer() | nil,
          seeders: integer() | nil,
          indexer_id: integer() | nil,
          scope: ReleaseCoverage.t() | nil,
          suspicious?: boolean(),
          misnumbered?: boolean(),
          failed_before?: boolean()
        }

  @doc "The card row for one search result with its assessment."
  @spec from(SearchResult.t(), Assessment.t()) :: t()
  def from(%SearchResult{} = result, %Assessment{reasons: reasons} = assessment),
    do: %{
      from(result)
      | suspicious?: :red_flag in reasons,
        misnumbered?: :numbering in reasons,
        scope: scope(result, assessment)
    }

  @doc "The card row for one release of the pick list, or for one search result on its own."
  @spec from(PickList.Entry.t() | SearchResult.t()) :: t()
  def from(%PickList.Entry{} = entry),
    do: %{from(entry.result, entry.assessment) | failed_before?: entry.failed_before?}

  def from(%SearchResult{} = result) do
    %__MODULE__{
      guid: result.guid,
      title: result.title,
      indexer: result.indexer_name || "Unknown",
      quality: if(is_atom(result.quality), do: Quality.label(result.quality)),
      size_bytes: result.size_bytes,
      seeders: result.seeders,
      indexer_id: result.indexer_id,
      scope: ReleaseCoverage.classify(result.title, nil)
    }
  end

  # `nil` (an exact match, or no show) and `:movie` are not coverage
  # scopes; the name alone is all there is to read.
  defp scope(_result, %Assessment{scope: scope}) when scope not in [nil, :movie], do: scope
  defp scope(result, %Assessment{}), do: ReleaseCoverage.classify(result.title, nil)
end
