defmodule MediaCentaur.Acquisition.Pursuits.UnresolvedTest do
  use MediaCentaur.DataCase, async: false

  import MediaCentaur.TestFactory

  alias MediaCentaur.Acquisition.Pursuits
  alias MediaCentaur.Acquisition.Pursuits.Commands.Dismiss
  alias MediaCentaur.Acquisition.Pursuits.{Event, Pursuit, Unresolved}

  defp episode(attrs \\ %{}) do
    create_pursuit(
      Map.merge(
        %{
          tmdb_id: "500",
          tmdb_type: "tv",
          title: "Sample Show",
          origin: "manual",
          season_number: 1,
          episode_number: 3,
          state: "exhausted"
        },
        attrs
      )
    )
  end

  defp ids, do: Enum.map(Unresolved.pursuits(), & &1.id)

  describe "pursuits/0" do
    # Owner report 2026-12-26: a download that gave up left the Activity tab
    # at once, and with it the record of what was tried.
    test "lists a download that gave up" do
      gave_up = episode()

      assert ids() == [gave_up.id]
    end

    test "lists a partly landed download for the episode it gave up on" do
      partial = episode(%{state: "partial", episode_number: 1})
      force_state(Pursuits.Units.single!(partial.id), "satisfied")

      create_pursuit_unit(partial, %{
        season_number: 1,
        episode_number: 2,
        position: 1,
        state: "exhausted"
      })

      assert ids() == [partial.id]
    end

    test "leaves out downloads that landed, were cancelled, or are running" do
      episode(%{state: "satisfied", episode_number: 4})
      episode(%{state: "cancelled", episode_number: 5})
      episode(%{state: "active", episode_number: 6})

      assert ids() == []
    end

    test "leaves out a download once a later one has started for the same episode" do
      first = episode()
      backdate(first, :inserted_at, ~U[2026-01-01 00:00:00Z])
      second = episode()

      assert ids() == [second.id]

      force_state(second, "active")
      force_state(Pursuits.Units.single!(second.id), "active")

      assert ids() == []
    end

    test "a later download of another episode changes nothing" do
      first = episode()
      backdate(first, :inserted_at, ~U[2026-01-01 00:00:00Z])
      episode(%{state: "active", episode_number: 4})

      assert ids() == [first.id]
    end

    test "leaves out a download whose episode is in the library" do
      episode(%{tmdb_id: "246810"})

      tv_series = create_tv_series(%{name: "Sample Show", tmdb_id: "246810"})
      season = create_season(%{tv_series_id: tv_series.id, season_number: 1})

      create_episode(%{
        season_id: season.id,
        episode_number: 3,
        content_url: "/library/Sample.Show.S01E03.mkv"
      })

      assert ids() == []
    end

    test "a typed search that gave up stays until it is dismissed" do
      typed =
        create_pursuit(%{
          recipe_type: "prowlarr_query",
          manual_query: "sample show s01e03",
          title: "sample show s01e03",
          origin: "manual",
          state: "exhausted"
        })

      assert ids() == [typed.id]
      assert {:ok, _pursuit} = Dismiss.execute(%{pursuit_id: typed.id})
      assert ids() == []
    end
  end

  describe "Pursuits.list_unresolved_rows/0" do
    test "draws the unresolved downloads as rows" do
      gave_up = episode()

      assert [%{id: id, state: :exhausted}] = Pursuits.list_unresolved_rows()
      assert id == gave_up.id
    end
  end

  describe "Dismiss.execute/1" do
    test "takes a given-up download off the list and says so in its history" do
      Phoenix.PubSub.subscribe(MediaCentaur.PubSub, MediaCentaur.Topics.acquisition_updates())
      gave_up = episode()

      assert {:ok, %Pursuit{dismissed_at: %DateTime{}}} = Dismiss.execute(%{pursuit_id: gave_up.id})

      assert ids() == []
      assert [%{kind: "pursuit_dismissed"}] = Repo.all(Event)
      assert_receive %MediaCentaur.Acquisition.Pursuits.Events.PursuitDismissed{}
    end

    test "a running download cannot be dismissed" do
      running = episode(%{state: "active"})

      assert {:error, :not_eligible} = Dismiss.execute(%{pursuit_id: running.id})
      assert Repo.reload!(running).dismissed_at == nil
    end

    test "dismissing twice changes nothing more" do
      gave_up = episode()
      assert {:ok, first} = Dismiss.execute(%{pursuit_id: gave_up.id})

      assert {:error, :not_eligible} = Dismiss.execute(%{pursuit_id: gave_up.id})
      assert Repo.reload!(gave_up).dismissed_at == first.dismissed_at
      assert length(Repo.all(Event)) == 1
    end
  end
end
