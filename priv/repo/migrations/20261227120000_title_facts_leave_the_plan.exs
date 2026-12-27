defmodule MediaCentaur.Repo.Migrations.TitleFactsLeaveThePlan do
  @moduledoc """
  A plan stored two facts about its title: the season sizes and each
  unit's air date. Each door had to pass them, and one that did not
  switched the rule that reads them off. They are read from the TMDB
  store when the plan is solved (`Acquisition.StoredFacts`), so the
  copies go.
  """
  use Ecto.Migration

  def change do
    alter table(:acquisition_plans) do
      remove :span_sizes, :map, null: false, default: %{}
    end

    alter table(:acquisition_plan_units) do
      remove :air_date, :date
    end
  end
end
