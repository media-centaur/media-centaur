defmodule MediaCentaur.Repo.DataMigrations.ReleaseAndSearchLimitsGoTest do
  use MediaCentaur.DataCase, async: false

  alias MediaCentaur.Repo
  alias MediaCentaur.Repo.DataMigrations.ReleaseAndSearchLimitsGo
  alias MediaCentaur.Settings

  @retired_keys ["pursuits.max_attempts", "auto_grab.max_attempts"]

  describe "sweep/1" do
    test "deletes the two retired settings rows and keeps the rest" do
      for key <- @retired_keys ++ ["auto_grab.pack_min_fit"] do
        Settings.find_or_create_entry!(%{key: key, value: %{"value" => 10}})
      end

      assert :ok = ReleaseAndSearchLimitsGo.sweep(Repo)

      remaining = Settings.get_by_keys(@retired_keys ++ ["auto_grab.pack_min_fit"])
      assert Map.keys(remaining) == ["auto_grab.pack_min_fit"]
    end

    test "is idempotent and a no-op on a clean database" do
      assert :ok = ReleaseAndSearchLimitsGo.sweep(Repo)
      assert :ok = ReleaseAndSearchLimitsGo.sweep(Repo)
      assert Settings.get_by_keys(@retired_keys) == %{}
    end
  end
end
