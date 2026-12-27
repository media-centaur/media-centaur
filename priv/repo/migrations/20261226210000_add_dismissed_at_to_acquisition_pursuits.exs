defmodule MediaCentaur.Repo.Migrations.AddDismissedAtToAcquisitionPursuits do
  @moduledoc """
  A download that gave up stays on the Activity tab until a person dismisses
  it, starts it again, or its episodes arrive. The dismissal is the one of
  those that is the person's own fact, so it is stored.
  """
  use Ecto.Migration

  def change do
    alter table(:acquisition_pursuits) do
      add :dismissed_at, :utc_datetime
    end
  end
end
