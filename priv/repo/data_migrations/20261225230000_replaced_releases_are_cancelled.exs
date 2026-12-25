defmodule MediaCentaur.Repo.DataMigrations.ReplacedReleasesAreCancelled do
  @moduledoc """
  A release somebody replaced with another pick did not fail (ADR-055, amended
  2026-12-25). It used to be stored as `failed`, or left `acquired` when it was
  already at the client, so the download page went on showing it as in progress.

  An `acquired` target that no unit of its unfinished pursuit points at is one
  of those. Nothing at the download client is touched.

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
      UPDATE acquisition_targets SET status = 'cancelled'
      WHERE status = 'failed' AND cancelled_reason = 'replaced_by_pick'
      """,
      []
    )

    repo.query!(
      """
      UPDATE acquisition_targets SET
        status = 'cancelled',
        cancelled_reason = 'replaced_by_pick',
        cancelled_at = updated_at
      WHERE status = 'acquired'
        AND pursuit_id IN (SELECT id FROM acquisition_pursuits WHERE state = 'active')
        AND id NOT IN (
          SELECT current_target_id FROM acquisition_pursuit_units WHERE current_target_id IS NOT NULL
        )
      """,
      []
    )

    :ok
  end
end
