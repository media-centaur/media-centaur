defmodule MediaCentaur.Acquisition.Pursuits.ThresholdsTest do
  use MediaCentaur.DataCase, async: false

  alias MediaCentaur.Acquisition.Pursuits.Thresholds
  alias MediaCentaur.Settings

  describe "load/0" do
    test "returns built-in defaults when no Settings entries are present" do
      assert %Thresholds{
               stall_window_hours: 24,
               zero_seeders_window_hours: 6
             } = Thresholds.load()
    end

    test "reads each key from Settings, falling back to defaults for missing ones" do
      Settings.find_or_create_entry!(%{key: "pursuits.stall_window_hours", value: %{"value" => 48}})

      assert %Thresholds{
               stall_window_hours: 48,
               zero_seeders_window_hours: 6
             } = Thresholds.load()
    end

    test "rejects non-positive values (treats them as missing → fallback to default)" do
      Settings.find_or_create_entry!(%{key: "pursuits.stall_window_hours", value: %{"value" => -5}})

      assert %Thresholds{stall_window_hours: 24} = Thresholds.load()
    end
  end
end
