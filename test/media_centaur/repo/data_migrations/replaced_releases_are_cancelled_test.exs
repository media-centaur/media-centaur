defmodule MediaCentaur.Repo.DataMigrations.ReplacedReleasesAreCancelledTest do
  use MediaCentaur.DataCase, async: false

  import MediaCentaur.TestFactory

  alias MediaCentaur.Repo
  alias MediaCentaur.Repo.DataMigrations.ReplacedReleasesAreCancelled

  test "a release a pick replaced is cancelled, whether it was marked failed or left open" do
    {pursuit, marked} =
      create_pursuit_with_target(%{status: "failed", cancelled_reason: "replaced_by_pick"})

    unit = pursuit_unit(pursuit)
    left_open = create_covering_target(pursuit, [unit], %{status: "acquired"})
    current = create_covering_target(pursuit, [Repo.reload!(unit)], %{status: "acquired"})

    {_pursuit, broken} =
      create_pursuit_with_target(%{tmdb_id: "2", status: "failed", cancelled_reason: "download_failed"})

    assert :ok = ReplacedReleasesAreCancelled.correct(Repo)
    assert :ok = ReplacedReleasesAreCancelled.correct(Repo)

    assert Repo.reload!(marked).status == "cancelled"

    assert %{status: "cancelled", cancelled_reason: "replaced_by_pick", cancelled_at: %DateTime{}} =
             Repo.reload!(left_open)

    assert Repo.reload!(current).status == "acquired"
    assert Repo.reload!(broken).status == "failed"
  end
end
