defmodule MediaCentaur.Acquisition.Pursuits.SnapshotsTest do
  use MediaCentaur.DataCase, async: false

  import MediaCentaur.TestFactory

  alias MediaCentaur.Acquisition.Pursuits.{Snapshot, Snapshots, Units}

  defp build(pursuit) do
    unit = Units.single!(pursuit.id)
    Snapshots.build(pursuit, unit, Units.current_target(unit))
  end

  describe "build/3" do
    test "freezes pursuit, unit, current target, and now into a Snapshot struct" do
      {pursuit, target} = create_pursuit_with_target()
      unit = Units.single!(pursuit.id)

      snapshot = build(pursuit)

      assert %Snapshot{} = snapshot
      assert snapshot.pursuit.id == pursuit.id
      assert snapshot.unit.id == unit.id
      assert snapshot.current_target.id == target.id
      assert %DateTime{} = snapshot.now
    end

    test "current_target is nil when the unit has no targets yet" do
      pursuit = create_pursuit()
      snapshot = build(pursuit)
      assert snapshot.current_target == nil
    end

    test "now is approximately the current UTC time (second-precision)" do
      pursuit = create_pursuit()
      before = DateTime.utc_now(:second)
      snapshot = build(pursuit)
      after_now = DateTime.utc_now(:second)

      assert DateTime.compare(snapshot.now, before) in [:gt, :eq]
      assert DateTime.compare(snapshot.now, after_now) in [:lt, :eq]
    end

    test "thresholds is loaded onto the snapshot" do
      pursuit = create_pursuit()
      snapshot = build(pursuit)
      assert %MediaCentaur.Acquisition.Pursuits.Thresholds{stall_window_hours: 24} = snapshot.thresholds
    end

    test "no observation timestamps → both observed? flags are false" do
      pursuit = create_pursuit()
      snapshot = build(pursuit)
      assert snapshot.stall_observed? == false
      assert snapshot.zero_seeders_observed? == false
      assert snapshot.stall_window_elapsed? == false
      assert snapshot.zero_seeders_window_elapsed? == false
    end

    test "stall_first_seen_at within window → observed but not yet elapsed" do
      {pursuit, _target} =
        create_pursuit_with_target(%{
          stall_first_seen_at: DateTime.add(DateTime.utc_now(:second), -60)
        })

      snapshot = build(pursuit)
      assert snapshot.stall_observed? == true
      assert snapshot.stall_window_elapsed? == false
    end

    test "stall_first_seen_at older than window → observed AND elapsed" do
      {pursuit, _target} =
        create_pursuit_with_target(%{
          stall_first_seen_at: DateTime.add(DateTime.utc_now(:second), -25 * 3600)
        })

      snapshot = build(pursuit)
      assert snapshot.stall_observed? == true
      assert snapshot.stall_window_elapsed? == true
    end

    test "zero_seeders_first_seen_at older than the 6h window → observed AND elapsed" do
      {pursuit, _target} =
        create_pursuit_with_target(%{
          zero_seeders_first_seen_at: DateTime.add(DateTime.utc_now(:second), -7 * 3600)
        })

      snapshot = build(pursuit)
      assert snapshot.zero_seeders_observed? == true
      assert snapshot.zero_seeders_window_elapsed? == true
    end
  end
end
