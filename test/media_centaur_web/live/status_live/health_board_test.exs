defmodule MediaCentaurWeb.StatusLive.HealthBoardTest do
  use MediaCentaur.Case, async: true

  alias MediaCentaurWeb.StatusLive.HealthBoard

  describe "board_subsystems/0" do
    test "lists the ten app subsystems in display order" do
      assert HealthBoard.board_subsystems() ==
               [
                 :watcher,
                 :pipeline,
                 :tmdb,
                 :http,
                 :playback,
                 :library,
                 :acquisition,
                 :social,
                 :self_update,
                 :system
               ]
    end
  end

  describe "feature/1, visible?/2 and visible/2 (ADR-081)" do
    test "social belongs to the Social feature; the app's own subsystems belong to none" do
      assert HealthBoard.feature(:social) == :social
      assert HealthBoard.feature(:acquisition) == :acquisition
      assert HealthBoard.feature(:library) == nil
      assert HealthBoard.feature(:system) == nil
    end

    test "a feature's subsystem shows while the feature is on; the app's own always" do
      assert HealthBoard.visible?(:social, MapSet.new([:social]))
      refute HealthBoard.visible?(:social, MapSet.new())
      assert HealthBoard.visible?(:library, MapSet.new())
    end

    test "visible/2 drops the tiles whose feature is off and keeps the order" do
      board = HealthBoard.build_board([], %{})
      assert Enum.map(board, & &1.component) == HealthBoard.board_subsystems()

      visible = HealthBoard.visible(board, MapSet.new())

      assert Enum.map(visible, & &1.component) ==
               HealthBoard.board_subsystems() -- [:social, :acquisition]

      visible = HealthBoard.visible(board, MapSet.new([:acquisition]))
      assert Enum.map(visible, & &1.component) == HealthBoard.board_subsystems() -- [:social]
    end
  end

  describe "label/1 and glyph/1" do
    test "maps each subsystem to a friendly label and a heroicon glyph" do
      assert HealthBoard.label(:pipeline) == "Media import"
      assert HealthBoard.label(:tmdb) == "Metadata"
      assert HealthBoard.label(:acquisition) == "Downloads"
      assert HealthBoard.label(:social) == "Social"
      assert HealthBoard.label(:self_update) == "Updates"
      assert "hero-" <> _ = HealthBoard.glyph(:pipeline)
      assert "hero-" <> _ = HealthBoard.glyph(:self_update)
    end

    test "unknown component falls back to system" do
      assert HealthBoard.label(:phoenix) == "System"
      assert HealthBoard.glyph(:nonsense) == HealthBoard.glyph(:system)
    end
  end

  describe "description/1" do
    test "every board subsystem has a non-empty plain-language description" do
      for component <- HealthBoard.board_subsystems() do
        description = HealthBoard.description(component)
        assert is_binary(description)
        assert String.length(description) > 0
      end
    end

    test "unknown component falls back to the system description" do
      assert HealthBoard.description(:phoenix) == HealthBoard.description(:system)
      assert HealthBoard.description(:nonsense) == HealthBoard.description(:system)
    end
  end

  describe "group_buckets/1" do
    alias MediaCentaur.ErrorReports.Bucket

    defp bucket(component, severity) do
      %Bucket{
        fingerprint: "fp-#{component}-#{severity}",
        component: component,
        normalized_message: "msg",
        display_title: "Title",
        severity: severity,
        count: 1,
        first_seen: ~U[2026-06-01 10:00:00Z],
        last_seen: ~U[2026-06-01 12:00:00Z],
        sample_entries: []
      }
    end

    test "groups buckets by component, folding framework comps under :system" do
      buckets = [bucket(:pipeline, :error), bucket(:ecto, :warning), bucket(:system, :warning)]
      grouped = HealthBoard.group_buckets(buckets)

      assert [%Bucket{component: :pipeline}] = grouped[:pipeline]
      # :ecto folds into :system alongside the native :system bucket
      assert length(grouped[:system]) == 2
    end

    test "every board subsystem has a (possibly empty) entry" do
      grouped = HealthBoard.group_buckets([])
      for s <- HealthBoard.board_subsystems(), do: assert(grouped[s] == [])
    end

    test "aliases the :nostr log component onto the social tile" do
      buckets = [
        bucket(:nostr, :warning),
        bucket(:social, :error),
        bucket(:phoenix, :warning)
      ]

      grouped = HealthBoard.group_buckets(buckets)

      assert length(grouped[:social]) == 2
      # an unrelated, unknown component still folds to :system
      assert length(grouped[:system]) == 1
    end
  end

  describe "tile_state/1" do
    defp severity_bucket(severity, component \\ :pipeline) do
      %MediaCentaur.ErrorReports.Bucket{
        fingerprint: "fp",
        component: component,
        normalized_message: "m",
        display_title: "t",
        severity: severity,
        count: 2,
        first_seen: ~U[2026-06-01 10:00:00Z],
        last_seen: ~U[2026-06-01 12:00:00Z],
        sample_entries: []
      }
    end

    test "no buckets => :ok with zero counts" do
      assert %{state: :ok, error_count: 0, warning_count: 0} = HealthBoard.tile_state([])
    end

    test "any error/critical => :error; counts reflect severities" do
      assert %{state: :error, error_count: 1, warning_count: 1} =
               HealthBoard.tile_state([severity_bucket(:error), severity_bucket(:warning)])

      assert %{state: :error} = HealthBoard.tile_state([severity_bucket(:critical)])
    end

    test "only warnings => :warning" do
      assert %{state: :warning, error_count: 0, warning_count: 2} =
               HealthBoard.tile_state([severity_bucket(:warning), severity_bucket(:warning)])
    end
  end

  describe "build_board/2" do
    alias MediaCentaurWeb.StatusLive.SubsystemView

    test "returns one SubsystemView per board subsystem, in order, with label/glyph/state" do
      buckets = [
        %MediaCentaur.ErrorReports.Bucket{
          fingerprint: "fp",
          component: :pipeline,
          normalized_message: "m",
          display_title: "t",
          severity: :error,
          count: 1,
          first_seen: ~U[2026-06-01 10:00:00Z],
          last_seen: ~U[2026-06-01 12:00:00Z],
          sample_entries: []
        }
      ]

      views = HealthBoard.build_board(buckets, %{})

      assert length(views) == 10
      assert Enum.map(views, & &1.component) == HealthBoard.board_subsystems()

      import_view = Enum.find(views, &(&1.component == :pipeline))
      assert %SubsystemView{label: "Media import", state: :error, error_count: 1} = import_view
      assert "hero-" <> _ = import_view.glyph
    end

    test "an otherwise-healthy subsystem whose prerequisite is unconfigured reads dormant" do
      views = HealthBoard.build_board([], %{tmdb: :tmdb, acquisition: :acquisition})

      assert %SubsystemView{state: :dormant} = Enum.find(views, &(&1.component == :tmdb))
      assert %SubsystemView{state: :dormant} = Enum.find(views, &(&1.component == :acquisition))
      assert %SubsystemView{state: :ok} = Enum.find(views, &(&1.component == :library))
    end

    test "a real error outranks dormancy — an unconfigured subsystem that failed still reads error" do
      buckets = [severity_bucket(:error, :tmdb)]

      views = HealthBoard.build_board(buckets, %{tmdb: :tmdb})

      assert %SubsystemView{state: :error, error_count: 1} =
               Enum.find(views, &(&1.component == :tmdb))
    end
  end

  describe "dormant_components/1" do
    @configured %{media_dirs: true, tmdb: true, tmdb_ready: true, acquisition: true, social: true}

    test "media directories gate the two subsystems that read them" do
      dormant = HealthBoard.dormant_components(%{@configured | media_dirs: false})

      assert dormant == %{watcher: :media_dirs, pipeline: :media_dirs}
    end

    test "media import also needs a tested TMDB key" do
      assert HealthBoard.dormant_components(%{@configured | tmdb_ready: false}) ==
               %{pipeline: :tmdb_ready}
    end

    test "each remaining prerequisite gates its own subsystem" do
      dormant =
        HealthBoard.dormant_components(%{@configured | tmdb: false, acquisition: false, social: false})

      assert dormant == %{tmdb: :tmdb, acquisition: :acquisition, social: :social}
    end

    test "a fully configured install has no dormant subsystems" do
      assert HealthBoard.dormant_components(@configured) == %{}
    end
  end

  describe "dormant_remedy/1" do
    test "every missing prerequisite names the one action that supplies it" do
      for prerequisite <- [:media_dirs, :tmdb, :tmdb_ready, :acquisition, :social] do
        remedy = HealthBoard.dormant_remedy(prerequisite)
        assert is_binary(remedy) and remedy != ""
        assert remedy =~ "Settings"
      end
    end

    test "a dormant tile carries what it is missing" do
      views = HealthBoard.build_board([], %{pipeline: :tmdb_ready})

      assert %MediaCentaurWeb.StatusLive.SubsystemView{state: :dormant, missing: :tmdb_ready} =
               Enum.find(views, &(&1.component == :pipeline))
    end
  end

  describe "tile_summary/1" do
    alias MediaCentaurWeb.StatusLive.SubsystemView

    defp view(state, error_count, warning_count) do
      %SubsystemView{
        component: :pipeline,
        label: "Media import",
        glyph: "hero-arrow-down-tray",
        state: state,
        error_count: error_count,
        warning_count: warning_count
      }
    end

    test "healthy reads calm" do
      assert HealthBoard.tile_summary(view(:ok, 0, 0)) == "No issues"
    end

    test "dormant names the state rather than claiming health" do
      assert HealthBoard.tile_summary(view(:dormant, 0, 0)) == "Not configured"
    end

    test "pluralizes and joins non-zero severity counts" do
      assert HealthBoard.tile_summary(view(:error, 1, 0)) == "1 error"
      assert HealthBoard.tile_summary(view(:error, 2, 1)) == "2 errors · 1 warning"
      assert HealthBoard.tile_summary(view(:warning, 0, 3)) == "3 warnings"
    end
  end

  describe "components_for/1" do
    test "a subsystem that is its own component returns just itself" do
      assert HealthBoard.components_for(:watcher) == [:watcher]
      assert HealthBoard.components_for(:acquisition) == [:acquisition]
    end

    test "social folds in the nostr wire tag" do
      assert Enum.sort(HealthBoard.components_for(:social)) == [:nostr, :social]
    end

    test "system absorbs the app components with no tile of their own" do
      assert Enum.sort(HealthBoard.components_for(:system)) == [:apps, :review, :settings, :system]
    end

    test "framework components never reach a subsystem" do
      all_mapped = Enum.flat_map(HealthBoard.board_subsystems(), &HealthBoard.components_for/1)

      for framework <- MediaCentaur.Log.Component.framework() do
        refute framework in all_mapped
      end
    end

    test "self_update is a declared hole — it has no component tag" do
      assert HealthBoard.components_for(:self_update) == []
    end
  end

  describe "log_filter/1" do
    alias MediaCentaur.Console.Entry
    alias MediaCentaur.Console.Filter

    defp entry(component, level) do
      %Entry{
        id: 1,
        timestamp: ~U[2026-09-17 10:00:00Z],
        level: level,
        component: component,
        message: "sample line"
      }
    end

    test "admits an info entry from the subsystem's own component" do
      assert Filter.matches?(entry(:watcher, :info), HealthBoard.log_filter(:watcher))
    end

    test "applies an :info floor, so debug never reaches a status panel" do
      refute Filter.matches?(entry(:watcher, :debug), HealthBoard.log_filter(:watcher))
    end

    test "rejects every component outside the subsystem" do
      filter = HealthBoard.log_filter(:watcher)

      refute Filter.matches?(entry(:ecto, :info), filter)
      refute Filter.matches?(entry(:pipeline, :error), filter)
    end

    test "a folded subsystem admits every component it folds" do
      filter = HealthBoard.log_filter(:social)

      assert Filter.matches?(entry(:social, :info), filter)
      assert Filter.matches?(entry(:nostr, :info), filter)
    end

    test "a subsystem with no components admits nothing" do
      filter = HealthBoard.log_filter(:self_update)

      refute Filter.matches?(entry(:system, :error), filter)
      refute Filter.matches?(entry(:self_update, :error), filter)
    end
  end

  describe "multi_component?/1" do
    test "true when the subsystem folds more than one component" do
      assert HealthBoard.multi_component?(:social)
      assert HealthBoard.multi_component?(:system)
    end

    test "false when the subsystem is its own single component" do
      refute HealthBoard.multi_component?(:watcher)
      refute HealthBoard.multi_component?(:acquisition)
    end

    test "false when the subsystem has no components at all" do
      refute HealthBoard.multi_component?(:self_update)
    end
  end
end
