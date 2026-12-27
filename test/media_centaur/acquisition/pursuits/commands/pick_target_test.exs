defmodule MediaCentaur.Acquisition.Pursuits.Commands.PickTargetTest do
  use MediaCentaur.DataCase, async: false

  use Oban.Testing, repo: MediaCentaur.Repo, engine: Oban.Engines.Lite

  import MediaCentaur.TestFactory

  alias MediaCentaur.Acquisition.Jobs.PursueTarget
  alias MediaCentaur.Acquisition.Pursuits
  alias MediaCentaur.Acquisition.Pursuits.Commands.{PickTarget, RequestDecision}
  alias MediaCentaur.Acquisition.Pursuits.Units
  alias MediaCentaur.DownloadClientStubs
  alias MediaCentaur.Repo
  alias MediaCentaur.Search.SearchResult

  @pack_hash "deadbeef00deadbeef00deadbeef00deadbeef00"

  setup do
    DownloadClientStubs.setup_qbittorrent_client()
    DownloadClientStubs.forward_deletes_to(self())
    :ok
  end

  defp season(count, attrs \\ %{}) do
    pursuit =
      create_pursuit(
        Map.merge(
          %{tmdb_id: "500", tmdb_type: "tv", title: "Sample Show", season_number: 1, episode_number: 1},
          attrs
        )
      )

    for position <- 1..(count - 1)//1 do
      create_pursuit_unit(pursuit, %{
        season_number: 1,
        episode_number: position + 1,
        position: position
      })
    end

    pursuit
  end

  defp downloading(pursuit, units, hash \\ @pack_hash) do
    create_covering_target(pursuit, units, %{
      status: "acquired",
      release_title: "Sample.Show.S01.1080p.WEB-DL",
      prowlarr_guid: "guid-#{hash}",
      torrent_hash: hash
    })
  end

  defp ask(pursuit, attrs \\ %{}),
    do: RequestDecision.execute(Map.merge(%{pursuit_id: pursuit.id, prompt: "Pick one."}, attrs))

  defp pick(pursuit, title) do
    PickTarget.execute(%{
      pursuit_id: pursuit.id,
      choice_label: title,
      result: %SearchResult{title: title, guid: title, indexer_id: 1, quality: :hd_1080p}
    })
  end

  defp units(pursuit), do: Units.for_pursuit(pursuit.id)
  defp release_of(unit), do: Units.current_target(unit).release_title
  defp outcomes(pursuit), do: Enum.map(Pursuits.detail_for(pursuit).unit_board.units, &outcome/1)
  defp outcome(row), do: Enum.map(row.attempts, & &1.outcome)

  describe "a pick for one episode of a pack that is downloading" do
    # Regression: the pack was marked ended for the one episode, or left
    # reading as in progress for it, depending on its status.
    test "leaves the pack and the other episodes alone" do
      pursuit = season(3)
      pack = downloading(pursuit, units(pursuit))
      backdate(pack, :inserted_at, DateTime.add(DateTime.utc_now(:second), -60))
      [_first, second, _third] = units(pursuit)
      {:ok, _pursuit} = ask(pursuit, %{unit_id: second.id})

      assert {:ok, _pursuit} = pick(pursuit, "Sample.Show.S01E02.2160p.WEB-DL")

      assert Repo.reload!(pack).status == "acquired"
      refute_receive {:qbit_delete, _params}, 50

      assert Enum.map(units(pursuit), &release_of/1) == [
               "Sample.Show.S01.1080p.WEB-DL",
               "Sample.Show.S01E02.2160p.WEB-DL",
               "Sample.Show.S01.1080p.WEB-DL"
             ]

      assert outcomes(pursuit) == [[:trying], [:trying, :stopped], [:trying]]
    end

    test "the pack is stopped once the last episode has moved off it" do
      pursuit = season(2)
      pack = downloading(pursuit, units(pursuit))

      for {unit, episode} <- Enum.with_index(units(pursuit), 1) do
        {:ok, _pursuit} = ask(pursuit, %{unit_id: unit.id})
        {:ok, _pursuit} = pick(pursuit, "Sample.Show.S01E0#{episode}.2160p.WEB-DL")
      end

      assert %{status: "cancelled", cancelled_reason: "replaced_by_pick"} = Repo.reload!(pack)
      assert_receive {:qbit_delete, %{"hashes" => @pack_hash, "deleteFiles" => "true"}}
    end
  end

  describe "a pick for the whole download" do
    test "another pack replaces the pack, and its download is stopped" do
      pursuit = season(3)
      pack = downloading(pursuit, units(pursuit))
      {:ok, _pursuit} = ask(pursuit)

      assert {:ok, _pursuit} = pick(pursuit, "Sample.Show.S01.2160p.WEB-DL")

      assert Repo.reload!(pack).status == "cancelled"
      assert_receive {:qbit_delete, %{"hashes" => @pack_hash}}
      assert Enum.all?(units(pursuit), &(release_of(&1) == "Sample.Show.S01.2160p.WEB-DL"))
      assert Enum.all?(units(pursuit), &is_nil(&1.awaiting_decision_at))
    end

    # A pack posted before an episode aired cannot contain it, whatever its
    # name says. The pick used to credit it by name alone.
    test "a pack is not credited with an episode that aired after it was posted" do
      pursuit = season(3)
      pack = downloading(pursuit, units(pursuit))

      {:ok, _record} =
        MediaCentaur.TMDB.Store.record_season_fetched(
          500,
          1,
          %{
            "season_number" => 1,
            "episodes" => [
              %{"episode_number" => 1, "air_date" => "2026-01-01"},
              %{"episode_number" => 2, "air_date" => "2026-01-08"},
              %{"episode_number" => 3, "air_date" => "2026-06-01"}
            ]
          },
          nil
        )

      {:ok, _pursuit} = ask(pursuit)

      early_pack = %SearchResult{
        title: "Sample.Show.S01.2160p.WEB-DL",
        guid: "early-pack",
        indexer_id: 1,
        quality: :hd_1080p,
        publish_date: "2026-03-01T00:00:00Z"
      }

      assert {:ok, _pursuit} =
               PickTarget.execute(%{
                 pursuit_id: pursuit.id,
                 choice_label: early_pack.title,
                 result: early_pack
               })

      assert Enum.map(units(pursuit), &release_of/1) == [
               "Sample.Show.S01.2160p.WEB-DL",
               "Sample.Show.S01.2160p.WEB-DL",
               "Sample.Show.S01.1080p.WEB-DL"
             ]

      assert Repo.reload!(pack).status == "acquired"
    end

    test "one pick answers for every episode; those it does not bring keep what they had" do
      pursuit = season(3)
      pack = downloading(pursuit, units(pursuit))
      {:ok, _pursuit} = ask(pursuit)

      assert {:ok, _pursuit} = pick(pursuit, "Sample.Show.S01E01.2160p.WEB-DL")

      assert Enum.all?(units(pursuit), &is_nil(&1.awaiting_decision_at))
      assert Repo.reload!(pack).status == "acquired"
    end

    test "an episode it does not bring searches again when its own release has failed" do
      pursuit = season(2)

      create_covering_target(pursuit, units(pursuit), %{
        status: "failed",
        cancelled_reason: "download_failed"
      })

      {:ok, _pursuit} = ask(pursuit)

      assert {:ok, _pursuit} = pick(pursuit, "Sample.Show.S01E01.2160p.WEB-DL")

      [_picked, other] = units(pursuit)
      assert Units.current_target(other).status == "seeking"
    end
  end

  test "an episode that has landed is not taken over by a pack" do
    pursuit = season(2)
    [first, _second] = units(pursuit)
    landed = downloading(pursuit, [first])
    force_state(Repo.reload!(first), "satisfied")

    assert {:ok, _pursuit} = pick(pursuit, "Sample.Show.S01.2160p.WEB-DL")

    assert hd(units(pursuit)).current_target_id == landed.id
  end

  describe "a pick that leaves other questions behind" do
    # The search behind the second episode stopped to ask, so its job is over:
    # clearing the question alone would leave nobody searching for it.
    test "searches again for an episode whose search had stopped to ask" do
      pursuit = season(2)
      [first, second] = units(pursuit)
      downloading(pursuit, [first])

      stopped =
        create_covering_target(pursuit, [second], %{
          status: "seeking",
          last_attempt_outcome: "pack_offered"
        })

      ask(pursuit, %{unit_id: first.id})
      ask(pursuit, %{unit_id: second.id})

      assert {:ok, _pursuit} = pick(pursuit, "Sample.Show.S01E01.1080p.WEB-DL")

      assert_enqueued(worker: PursueTarget, args: %{"target_id" => stopped.id})
      assert Repo.reload!(stopped).last_attempt_outcome == nil
      refute Repo.reload!(second).awaiting_decision_at
    end

    test "leaves the question about another typed search open" do
      pursuit = create_pursuit(%{recipe_type: "prowlarr_query", manual_query: "Sample Show {a,b}"})
      other = create_pursuit_unit(pursuit, %{query: "Sample Show b", position: 1})
      [first, _other] = units(pursuit)
      ask(pursuit, %{unit_id: first.id})
      ask(pursuit, %{unit_id: other.id})

      assert {:ok, _pursuit} = pick(pursuit, "Sample.Show.a.1080p")

      refute Repo.reload!(first).awaiting_decision_at
      assert Repo.reload!(other).awaiting_decision_at
    end
  end
end
