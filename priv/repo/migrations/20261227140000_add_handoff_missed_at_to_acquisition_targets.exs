defmodule MediaCentaur.Repo.Migrations.AddHandoffMissedAtToAcquisitionTargets do
  @moduledoc """
  When the download client answered, after the hand-off window, without a
  release it was handed. The saved fact `Pursuits.Policy` fails the release
  on; write-once, set by `Pursuits.Observations`.
  """
  use Ecto.Migration

  def change do
    alter table(:acquisition_targets) do
      add :handoff_missed_at, :utc_datetime
    end
  end
end
