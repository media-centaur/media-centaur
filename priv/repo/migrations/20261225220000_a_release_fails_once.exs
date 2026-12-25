defmodule MediaCentaur.Repo.Migrations.AReleaseFailsOnce do
  @moduledoc """
  A release fails once, on its target, and counts once on each unit.

  * `files_problem` (seen before the target ended) and `cancelled_detail`
    (kept after) were the same fact. They become `failure_reason`.
  * `attempt_count` on the unit repeated the length of `tried_release_guids`
    and drifted from it. It goes.

  The row updates here only carry a dropped column into its replacement, and
  back. The rest is the data migration of the same name.
  """
  use Ecto.Migration

  def up do
    rename table(:acquisition_targets), :files_problem, to: :failure_reason
    flush()

    # credo:disable-for-next-line MediaCentaur.Credo.Checks.RowMutationInSchemaMigration
    execute("""
    UPDATE acquisition_targets SET failure_reason = cancelled_detail
    WHERE cancelled_detail IS NOT NULL
    """)

    alter table(:acquisition_targets) do
      remove :cancelled_detail
    end

    alter table(:acquisition_pursuit_units) do
      remove :attempt_count
    end
  end

  def down do
    alter table(:acquisition_pursuit_units) do
      add :attempt_count, :integer, null: false, default: 0
    end

    alter table(:acquisition_targets) do
      add :cancelled_detail, :string
    end

    flush()

    # credo:disable-for-next-line MediaCentaur.Credo.Checks.RowMutationInSchemaMigration
    execute("""
    UPDATE acquisition_pursuit_units
    SET attempt_count = json_array_length(COALESCE(tried_release_guids, '[]'))
    """)

    # credo:disable-for-next-line MediaCentaur.Credo.Checks.RowMutationInSchemaMigration
    execute(
      "UPDATE acquisition_targets SET cancelled_detail = failure_reason WHERE status = 'failed'"
    )

    rename table(:acquisition_targets), :failure_reason, to: :files_problem
  end
end
