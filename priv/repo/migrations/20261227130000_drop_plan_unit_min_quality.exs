defmodule MediaCentaur.Repo.Migrations.DropPlanUnitMinQuality do
  @moduledoc """
  A plan unit could carry its own quality floor. Nothing has set one
  since a title's lower-quality acceptance moved to the plan's criteria
  (ADR-063), so the solve no longer groups units by it and the column
  goes.
  """
  use Ecto.Migration

  def change do
    alter table(:acquisition_plan_units) do
      remove :min_quality, :string
    end
  end
end
