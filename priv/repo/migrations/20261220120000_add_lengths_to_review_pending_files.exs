defmodule MediaCentaur.Repo.Migrations.AddLengthsToReviewPendingFiles do
  use Ecto.Migration

  # What contradicts a review item's match when the file is far from the
  # matched film's length (`Pipeline.Stages.Search`): the file's playing
  # time and the film's runtime, both in seconds. Null on every other row.
  def change do
    alter table(:review_pending_files) do
      add :file_duration_seconds, :integer
      add :match_runtime_seconds, :integer
    end
  end
end
