defmodule MediaCentaur.Repo.Migrations.ASearchRunsOnce do
  @moduledoc """
  A replacement search runs once: it chooses a release, asks, or ends its
  unit. Nothing counts searches any more, so the target's `attempt_count`
  goes.
  """
  use Ecto.Migration

  def up do
    alter table(:acquisition_targets) do
      remove :attempt_count
    end
  end

  def down do
    alter table(:acquisition_targets) do
      add :attempt_count, :integer, null: false, default: 0
    end
  end
end
