defmodule MediaCentaur.Repo.DataMigrations.ReleaseAndSearchLimitsGo do
  @moduledoc """
  A unit is given another release for as long as an acceptable one is left,
  and gives up when its search finds none. The two counts that used to end it
  have no reader: `pursuits.max_attempts` (releases per unit) and
  `auto_grab.max_attempts` (searches per target, the Settings → Acquisition
  "Search attempts" control). Their settings rows are deleted.

  This file is **append-only**. Never edit a shipped data migration.

  Raw SQL, snapshot-style: no live schema aliases. Idempotent — a second run
  finds nothing to delete.
  """
  use Ecto.Migration

  @drop_settings "DELETE FROM settings_entries WHERE key IN ('pursuits.max_attempts', 'auto_grab.max_attempts')"

  def up, do: sweep(repo())

  def down, do: :ok

  @doc "Deletes the two retired settings rows. Returns `:ok`."
  def sweep(repo) do
    repo.query!(@drop_settings, [])
    :ok
  end
end
