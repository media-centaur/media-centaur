defmodule MediaCentaurWeb.LibraryProgressTest do
  use MediaCentaur.Case, async: true

  import MediaCentaur.TestFactory

  alias MediaCentaurWeb.LibraryProgress

  defp record(item_id, episode_id, completed),
    do: build_progress(%{playable_item_id: item_id, episode_id: episode_id, completed: completed})

  describe "merge_progress_records/2" do
    test "an item covering two episodes is replaced under both" do
      held = [record("range", "e6", false), record("other", "e8", false), record("range", "e7", false)]
      changed = [record("range", "e7", true), record("range", "e6", true)]

      merged = LibraryProgress.merge_progress_records(held, changed)

      assert merged |> Enum.map(&{&1.playable_item.container_id, &1.completed}) |> Enum.sort() ==
               [{"e6", true}, {"e7", true}, {"e8", false}]
    end

    test "the records of an item not held yet are added" do
      assert [%{playable_item_id: "new"}] =
               LibraryProgress.merge_progress_records([], [record("new", "e1", true)])
    end

    test "nothing changed leaves the records alone" do
      held = [record("other", "e8", false)]
      assert LibraryProgress.merge_progress_records(held, []) == held
    end
  end
end
