defmodule MediaCentaur.Repo.DataMigrations.AReleaseFailsOnce do
  @moduledoc """
  Brings old rows to the rule that a release fails once, on its target, and
  counts once on each unit (ADR-055, amended 2026-12-25).

  * A target ended because its release failed is `failed`, as a refused one
    already was. `cancelled` is left to the other endings.
  * A release the search found was only listed on its unit once it had failed.
    One that is downloading now is listed too, or it would not be counted.

  This file is **append-only**. Never edit a shipped data migration.

  Raw SQL, snapshot-style: no live schema aliases. Idempotent: a second run
  finds nothing to change.
  """
  use Ecto.Migration

  def up, do: correct(repo())

  def down, do: :ok

  @doc "Corrects both kinds of row. Returns `:ok`."
  def correct(repo) do
    repo.query!(
      """
      UPDATE acquisition_targets SET status = 'failed'
      WHERE status = 'cancelled' AND cancelled_reason IN ('download_failed', 'zero_seeders')
      """,
      []
    )

    repo.query!(
      """
      UPDATE acquisition_pursuit_units SET tried_release_guids =
        json_insert(COALESCE(tried_release_guids, '[]'), '$[#]',
          (SELECT t.prowlarr_guid FROM acquisition_targets t WHERE t.id = current_target_id))
      WHERE state = 'active' AND EXISTS (
        SELECT 1 FROM acquisition_targets t
        WHERE t.id = current_target_id AND t.status = 'acquired' AND t.prowlarr_guid IS NOT NULL
          AND NOT EXISTS (
            SELECT 1 FROM json_each(COALESCE(tried_release_guids, '[]')) g
            WHERE g.value = t.prowlarr_guid
          )
      )
      """,
      []
    )

    :ok
  end
end
