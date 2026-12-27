defmodule MediaCentaurWeb.LibraryProgress do
  @moduledoc """
  Pure helpers for watch progress on a page: the merge logic the title
  detail host uses to fold the records a progress event carries into the
  records it holds, without reloading them.
  """

  # --- Progress record merging ---

  @doc """
  Puts the changed records in place of those the page holds of the same
  items. A page holds one profile's records: one per playable item,
  listed under every episode the item covers, so an item is replaced
  whole.
  """
  @spec merge_progress_records([map()], [map()]) :: [map()]
  def merge_progress_records(records, changed) do
    changed_item_ids = MapSet.new(changed, & &1.playable_item_id)
    Enum.reject(records, &(&1.playable_item_id in changed_item_ids)) ++ changed
  end

  def merge_extra_progress(records, nil), do: records

  def merge_extra_progress(records, changed) do
    case Enum.find_index(records, &(&1.extra_id == changed.extra_id)) do
      nil -> [changed | records]
      index -> List.replace_at(records, index, changed)
    end
  end
end
