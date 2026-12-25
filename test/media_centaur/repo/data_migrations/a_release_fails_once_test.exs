defmodule MediaCentaur.Repo.DataMigrations.AReleaseFailsOnceTest do
  use MediaCentaur.DataCase, async: false

  import MediaCentaur.TestFactory

  alias MediaCentaur.Repo
  alias MediaCentaur.Repo.DataMigrations.AReleaseFailsOnce

  defp target(attrs), do: attrs |> create_pursuit_with_target() |> elem(1)
  defp status(target), do: Repo.reload!(target).status

  test "a target whose release failed is failed; other endings stay cancelled" do
    failed = target(%{status: "cancelled", cancelled_reason: "download_failed"})
    seedless = target(%{tmdb_id: "2", status: "cancelled", cancelled_reason: "zero_seeders"})
    stopped = target(%{tmdb_id: "3", status: "cancelled", cancelled_reason: "pursuit_cancelled"})

    assert :ok = AReleaseFailsOnce.correct(Repo)

    assert status(failed) == "failed"
    assert status(seedless) == "failed"
    assert status(stopped) == "cancelled"
  end

  test "the release downloading now is listed once on its unit, however often this runs" do
    {pursuit, _target} =
      create_pursuit_with_target(%{
        status: "acquired",
        prowlarr_guid: "current",
        tried_release_guids: ["earlier"]
      })

    assert :ok = AReleaseFailsOnce.correct(Repo)
    assert :ok = AReleaseFailsOnce.correct(Repo)

    assert pursuit_unit(pursuit).tried_release_guids == ["earlier", "current"]
  end
end
