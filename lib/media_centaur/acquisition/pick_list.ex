defmodule MediaCentaur.Acquisition.PickList do
  @moduledoc """
  The list of releases a person picks from: the plan board's swap list
  (`Plans.Alternatives.for_unit/1`) and a download's decision card
  (`Acquisition.assess_alternatives_for/2`). Each caller brings the
  releases it found and its own records; what is listed, in what order
  and how many is decided here, so the two lists cannot differ.

  ## What is listed

  A release of the title that contains the unit (`Search.Assessment`,
  scope `:covering`). The quality bounds do not apply: a person may go
  outside them. A release flagged as bait, or carrying another episode's
  title, is listed and marked, never hidden; an automatic choice never
  takes one (`Acquisition.Choosing`).

  A release that **failed before** for the unit is listed too, last and
  marked: the person decides whether to try it again. An automatic choice
  never retakes one.

  A **hidden** release is not listed and not counted: the one the unit
  already has, and on a plan the ones a person removed.

  Everything else the gates refuse is left out and counted by the first
  gate it failed.

  A typed query has no criteria to judge by: every result is listed.

  ## Order and length

  Releases that have not failed come first, in `Search.PickerOrder`; then
  those that failed before, in the same order. The list holds at most
  #{12} releases.

  Pure module — no I/O, no DB.
  """

  alias MediaCentaur.Search.{Assessment, Criteria, PickerOrder, Quality, ReleaseCoverage, SearchResult}

  defmodule Entry do
    @moduledoc "One listed release: the result, how the gates judged it, and whether it failed before for the unit."

    alias MediaCentaur.Search.{Assessment, SearchResult}

    @enforce_keys [:result, :assessment]
    defstruct [:result, :assessment, failed_before?: false]

    @type t :: %__MODULE__{
            result: SearchResult.t(),
            assessment: Assessment.t(),
            failed_before?: boolean()
          }
  end

  @length 12
  # Gates a listed release may fail: it is shown marked.
  @marked [:red_flag, :numbering]

  @type t :: %{offered: [Entry.t()], left_out: [{Assessment.reason(), pos_integer()}]}

  @type option ::
          {:failed_before, MapSet.t(String.t())}
          | {:hidden, MapSet.t(String.t())}
          | {:size_preference, Quality.size_preference()}

  @doc """
  The list for `results`, judged against the unit's `criteria` (`nil` for
  a typed query), ordered for a pick that is for the `wanted` units. All
  three options are required.
  """
  @spec build([SearchResult.t()], Criteria.t() | nil, [ReleaseCoverage.unit()], [option()]) :: t()
  def build(results, criteria, wanted, opts) when is_list(results) do
    failed_before = Keyword.fetch!(opts, :failed_before)
    hidden = Keyword.fetch!(opts, :hidden)
    size_preference = Keyword.fetch!(opts, :size_preference)

    {offered, left_out} =
      results
      |> Enum.reject(&MapSet.member?(hidden, &1.guid))
      |> Enum.map(fn result ->
        %Entry{
          result: result,
          assessment: assess(result, criteria),
          failed_before?: MapSet.member?(failed_before, result.guid)
        }
      end)
      |> Enum.split_with(&Assessment.accepted?(&1.assessment, ignoring: @marked))

    %{
      offered:
        offered
        |> Enum.sort_by(fn %Entry{} = entry ->
          {entry.failed_before?,
           PickerOrder.key(entry.result, entry.assessment, wanted, size_preference)}
        end)
        |> Enum.take(@length),
      left_out:
        left_out
        |> Enum.frequencies_by(&first_bar/1)
        |> Enum.sort_by(fn {reason, _count} ->
          Enum.find_index(Assessment.reasons(), &(&1 == reason))
        end)
    }
  end

  defp assess(_result, nil), do: %Assessment{reasons: []}
  defp assess(result, %Criteria{} = criteria), do: Assessment.assess(result, criteria, scope: :covering)

  # The gate that kept a release off the list: the first it failed other
  # than the ones a listed release may fail.
  defp first_bar(%Entry{assessment: %Assessment{reasons: reasons}}), do: List.first(reasons -- @marked)
end
