defmodule MediaCentaurWeb.Storybook.Acquisition.PlanModal do
  @moduledoc """
  The plan-flow modal (UIDR-014): targeting picker → the board as a
  manifest (UIDR-029 as amended 2026-11-06) → the acts in the frame's
  foot, one continuous URL-driven surface. The board is one list of
  lines — each release with the cells it covers, then the outcomes with
  theirs — under the verdict in the pinned block, over the receipts
  (*How we searched*, always shown). The cell vocabulary — searching
  (dashed/pulsing), assigned (filled; a release line's cells fuse into
  its capsule), below-preference (info hollow — releases exist, all
  under the quality preference), unfound (amber hollow), dropped
  (struck through) — is the same language the pursuit card's segmented
  progress and the UnitBoard drill-down speak. Boards come from the
  real projection, `Plans.Board.assemble/3`.
  """

  use PhoenixStorybook.Story, :component

  alias MediaCentaur.Acquisition.Targeting
  alias MediaCentaur.Acquisition.ViewModels.SearchProgressPanel
  alias MediaCentaur.Acquisition.ViewModels.{GapEvidence, GapVerdict}
  alias MediaCentaur.Acquisition.ViewModels.PlanBoard
  alias MediaCentaur.Library.Person
  alias MediaCentaur.TMDB.{ReleaseWindow, Title}
  alias MediaCentaur.Search.IndexerHealth
  alias MediaCentaurWeb.Components.Detail.TitlePreview
  alias MediaCentaurWeb.Components.Detail.Facet

  def function, do: &MediaCentaurWeb.Components.Acquisition.PlanModal.plan_modal/1
  def render_source, do: :function

  # A self-contained gradient standing in for a TMDB backdrop — the
  # shell's cinematic layer demonstrated without hotlinking artwork.
  @sample_backdrop "data:image/svg+xml;utf8," <>
                     "<svg xmlns='http://www.w3.org/2000/svg' width='1280' height='720'>" <>
                     "<defs><linearGradient id='g' x1='0' y1='0' x2='1' y2='1'>" <>
                     "<stop offset='0' stop-color='%232b3a5c'/>" <>
                     "<stop offset='1' stop-color='%230d1017'/></linearGradient></defs>" <>
                     "<rect width='1280' height='720' fill='url(%23g)'/></svg>"

  # The movie boards' subject — what an empty board's switches act on.
  @subject Title.new!(%{tmdb_id: 246_813, media_type: :movie, name: "Sample Movie", year: "2026"})

  # The subject's tracking facts (`Title.Logic.tracking_attrs/2`): a film
  # with a release ahead offers both switches, one that is out Auto-grab
  # alone.
  @tracking %{
    media_type: :movie,
    release_ahead?: true,
    approval_policy: "automatic",
    acquisition?: true,
    auto_grab?: true
  }

  def variations do
    [
      %Variation{
        id: :loading,
        description:
          "Loading, already dressed — the picked search result's identity (title, poster, " <>
            "backdrop) paints immediately; TMDB detail fills in behind it. No gray box.",
        attributes: %{
          open: true,
          stage: :loading,
          backdrop_url: @sample_backdrop,
          identity: %Title{
            tmdb_id: 246_810,
            media_type: :tv_series,
            name: "Sample Show",
            year: "2008",
            poster_path: nil
          }
        }
      },
      %Variation{
        id: :loading_bare,
        description:
          "Loading with nothing in hand (a shared / refreshed plan link) — the scrim-only " <>
            "shell and the spinner line.",
        attributes: %{open: true, stage: :loading}
      },
      %Variation{
        id: :targeting,
        description:
          "The picker wearing the series backdrop (UIDR-014 — the TV path gets the same " <>
            "cinematic shell as the movie confirm). Quick-action presets, tri-state season " <>
            "rows collapsed by default; season 1 expanded showing the episode drill-in: the " <>
            "in-library row greyed (shown, never hidden), the unaired row inert. The footer " <>
            "is Cancel and the Download split (the main segment performs the mode the " <>
            "picker was opened with, its menu the other), nothing about the future: " <>
            "following the series is the ladder's act on the watchlist, never a download's.",
        attributes: %{
          open: true,
          stage: :targeting,
          backdrop_url: @sample_backdrop,
          selection: selection(),
          chosen: {:eval, ~s|MapSet.new([{1, 2}, {1, 3}, {2, 1}])|},
          disclosures: {:eval, ~s|MapSet.new(["plan-season-246810-1"])|},
          mode: :manually_select_release
        }
      },
      %Variation{
        id: :targeting_menu_open,
        description:
          "The Download split's menu open: the one other mode, opening upward from the " <>
            "footer's end so a list at the bottom of the scrolling body stays in view.",
        attributes: %{
          open: true,
          stage: :targeting,
          backdrop_url: @sample_backdrop,
          selection: selection(),
          chosen: {:eval, ~s|MapSet.new([{1, 2}, {1, 3}, {2, 1}])|},
          disclosures: {:eval, ~s|MapSet.new()|},
          mode: :auto_select_best_release,
          menu_open: true
        }
      },
      %Variation{
        id: :targeting_no_artwork,
        description:
          "The picker when TMDB has no backdrop — the scrim-only shell; poster thumb and " <>
            "title carry the identity.",
        attributes: %{
          open: true,
          stage: :targeting,
          selection: selection(),
          chosen: {:eval, ~s|MapSet.new([{1, 2}])|},
          disclosures: {:eval, ~s|MapSet.new()|},
          mode: :manually_select_release
        }
      },
      %Variation{
        id: :movie_confirm,
        description:
          "The movie fast path, now a detail-page-shaped preview so the pick reads as \"of\" " <>
            "that movie: hero (backdrop + logo, both rendered live from TMDB in the app — nil " <>
            "here pins the title fallback + film-icon frame), metadata row, overview, the same " <>
            "facet strip the owned detail panel shows (director, rating, language, studio, " <>
            "genres), and a top-cast strip. The movie is out, so the footer carries the two " <>
            "verbs that mean something: Cancel · Download.",
        attributes: %{
          open: true,
          stage: :movie_confirm,
          mode: :manually_select_release,
          movie: %TitlePreview{
            media_type: :movie,
            tmdb_id: "777",
            title: "Sample Movie",
            tagline: "Every confirmation counts.",
            overview:
              "A drifter arrives in a coastal town the day the lighthouse goes dark and " <>
                "finds every clock stopped at the same minute — confirming you picked the " <>
                "right Sample Movie is exactly what this preview is for.",
            backdrop_url: nil,
            logo_url: nil,
            poster_url: nil,
            metadata_items: ["2010", "2h 19m", "R", "US"],
            facets: [
              Facet.text("Director", "Jane Director"),
              Facet.rating("Rating", 8.2, 26_000),
              Facet.text("Original language", "en"),
              Facet.text("Studio", "Sample Studio"),
              Facet.chips("Genres", ["Drama", "Mystery"])
            ],
            cast: [
              %Person{name: "Actor One", character: "The Drifter", order: 0},
              %Person{name: "Actor Two", character: "Lighthouse Keeper", order: 1},
              %Person{name: "Actor Three", character: "Sheriff", order: 2},
              %Person{name: "Actor Four", character: "Diner Owner", order: 3}
            ],
            in_library?: false
          }
        }
      },
      %Variation{
        id: :movie_confirm_upcoming,
        description:
          "A movie that isn't out yet — the same footer as a released one (Cancel and " <>
            "Download); watching for its release is the ladder's act on the watchlist.",
        attributes: %{
          open: true,
          stage: :movie_confirm,
          backdrop_url: @sample_backdrop,
          mode: :manually_select_release,
          movie: %TitlePreview{
            media_type: :movie,
            tmdb_id: "779",
            title: "Sample Movie",
            tagline: "Coming next year.",
            overview: "Announced, dated, and not yet released — nothing to grab, only to watch for.",
            metadata_items: ["2027", "PG-13", "US"],
            facets: [Facet.text("Director", "Jane Director")],
            in_library?: false
          }
        }
      },
      %Variation{
        id: :movie_confirm_sparse,
        description:
          "The same stage when TMDB has nothing beyond the title — no artwork, no facts, no " <>
            "cast; just the title over the film-icon frame, and the already-in-library state " <>
            "disabling the CTA.",
        attributes: %{
          open: true,
          stage: :movie_confirm,
          mode: :manually_select_release,
          movie: %TitlePreview{
            media_type: :movie,
            tmdb_id: "778",
            title: "Sample Movie",
            in_library?: true
          }
        }
      },
      %Variation{
        id: :movie_confirm_menu_open,
        description:
          "The movie confirm's Download split with its menu open — the same control as the picker's.",
        attributes: %{
          open: true,
          stage: :movie_confirm,
          mode: :auto_select_best_release,
          menu_open: true,
          movie: %TitlePreview{
            media_type: :movie,
            tmdb_id: "780",
            title: "Sample Movie",
            metadata_items: ["2010", "2h 19m"],
            in_library?: false
          }
        }
      },
      %Variation{
        id: :board_planning,
        description:
          "Mid-flight — the searching verdict in the pinned block, the pack's line, a searching " <>
            "line with dashed cells, a dropped line; the receipts narrate the search beneath " <>
            "(the latest term over the done/active/pending steps). The foot is a one-press Stop " <>
            "searching (no confirmation — nothing is lost by stopping); Discard with confirmation " <>
            "belongs to ready boards only (UIDR-029).",
        attributes: %{
          open: true,
          stage: :board,
          board: board(:planning),
          gap_verdict: gap_verdict(:searching),
          search_progress: %SearchProgressPanel.View{
            rows: [
              %SearchProgressPanel.Row{
                scope: :series,
                kind: :primary,
                state: :done,
                label: "Complete series",
                detail: "nothing usable found"
              },
              %SearchProgressPanel.Row{
                scope: :season,
                kind: :primary,
                state: :active,
                label: "Season packs",
                detail: "searching — 4 terms…"
              },
              %SearchProgressPanel.Row{
                scope: :episode,
                kind: :primary,
                state: :pending,
                label: "Individual episodes",
                detail: "single episodes, only for what's still missing"
              }
            ]
          },
          last_activity: "Sample Show S01E03 — 2 known from an earlier search"
        }
      },
      %Variation{
        id: :board_planning_fallback,
        description:
          "One wanted episode whose single was not found — the primary step is done and the " <>
            "search has moved to the fallback steps, which only look for packs to offer " <>
            "(spec 2026-09-17, fit-first search order). The headline says so.",
        attributes: %{
          open: true,
          stage: :board,
          board: board(:planning),
          gap_verdict: gap_verdict(:searching_fallback),
          search_progress: %SearchProgressPanel.View{
            rows: [
              %SearchProgressPanel.Row{
                scope: :episode,
                kind: :primary,
                state: :done,
                label: "Individual episodes",
                detail: "nothing usable found"
              },
              %SearchProgressPanel.Row{
                scope: :season,
                kind: :fallback,
                state: :active,
                label: "Season packs to offer",
                detail: "searching — 2 terms…"
              },
              %SearchProgressPanel.Row{
                scope: :series,
                kind: :fallback,
                state: :pending,
                label: "Complete series to offer",
                detail: "a wider pack to offer, only if something is still missing"
              }
            ]
          },
          last_activity: "Sample Show S01E03 — 0 known (live)"
        }
      },
      %Variation{
        id: :board_ready,
        description:
          "Ready — the shell keeps the title's backdrop through the board (no themed → plain " <>
            "regression mid-flow); the season pack's line with its capsule, the single's line, " <>
            "a not-found line carrying Search again, the acts in the foot.",
        attributes: %{
          open: true,
          stage: :board,
          backdrop_url: @sample_backdrop,
          board: board(:ready),
          gap_verdict: gap_verdict(:tv_nothing),
          last_activity: "9 searches · 6 from corpus"
        }
      },
      %Variation{
        id: :board_discard_armed,
        description:
          "Discard armed — the first click landed, so the footer control relabels and turns " <>
            "danger. Losing a draft is costly but recoverable, so it is the house arm gesture " <>
            "rather than an overlay (MC0027 tier 2): nothing can open behind the modal it " <>
            "belongs to, because nothing opens at all.",
        attributes: %{
          open: true,
          stage: :board,
          backdrop_url: @sample_backdrop,
          board: board(:ready),
          gap_verdict: gap_verdict(:tv_nothing),
          last_activity: "9 searches · 6 from corpus",
          discard_armed: true
        }
      },
      %Variation{
        id: :board_gaps_search_blind,
        description:
          "The gap search ran while search was blind (every enabled indexer backed off, " <>
            "UIDR-016) — the banner says availability couldn't be checked instead of " <>
            "presenting unavailability as knowledge. Search again stays.",
        attributes: %{
          open: true,
          stage: :board,
          backdrop_url: @sample_backdrop,
          board: board(:blind_gap),
          gap_verdict: gap_verdict(:blind),
          search_health: %IndexerHealth{
            state: :blind,
            checked_at: ~U[2026-08-01 00:00:00Z],
            retry_at: ~U[2026-08-01 00:25:00Z],
            enabled_count: 1,
            backed_off: [%{name: "Indexer A", retry_at: ~U[2026-08-01 00:25:00Z]}]
          },
          last_activity: "Searched: Sample Movie — couldn't reach any indexer",
          subject: @subject
        }
      },
      %Variation{
        id: :board_gap_rejected,
        description:
          "The adaptive verdict's rejected world (UIDR-022): results came back but every one " <>
            "failed a gate, so the banner names the count with the receipts beneath and offers " <>
            "the escape hatch — the recourse for a matcher false-negative.",
        attributes: %{
          open: true,
          stage: :board,
          backdrop_url: @sample_backdrop,
          board: board(:blind_gap),
          gap_verdict: gap_verdict(:rejected),
          subject: @subject
        }
      },
      %Variation{
        id: :board_gap_rejected_open,
        description:
          "The escape hatch open: the shared alternatives panel in its :rejected variant — " <>
            "each row carries the gate it failed as muted text, choosing routes through the " <>
            "identity override, and the corpus-refresh verb doesn't apply.",
        attributes: %{
          open: true,
          stage: :board,
          backdrop_url: @sample_backdrop,
          board: board(:blind_gap),
          gap_verdict: gap_verdict(:rejected),
          rejected: %{unit_id: "story-unit-movie-gap", items: rejected_items()}
        }
      },
      %Variation{
        id: :board_gap_rejected_series_open,
        description:
          "A series board's rejected list open. It only shows: a rejected release has no unit to be " <>
            "assigned to, so there are no radios and each row is the nav item. Rows run by reason in " <>
            "gate order; the last line counts the rows past the first hundred.",
        attributes: %{
          open: true,
          stage: :board,
          backdrop_url: @sample_backdrop,
          board: board(:ready),
          gap_verdict: gap_verdict(:tv_rejected),
          rejected: %{unit_id: nil, items: series_rejected_items(), more: 37},
          subject: @subject
        }
      },
      %Variation{
        id: :board_gap_stale,
        description:
          "Zero raw results, but the knowledge is older than the corpus freshness window — " <>
            "the headline carries the age and the evidence line points at the live remedy " <>
            "instead of presenting cached emptiness as \"right now\".",
        attributes: %{
          open: true,
          stage: :board,
          backdrop_url: @sample_backdrop,
          board: board(:blind_gap),
          gap_verdict: gap_verdict(:stale),
          subject: @subject
        }
      },
      %Variation{
        id: :board_gap_no_evidence,
        description:
          "No search term has a corpus record (search failed or records aged out) — an " <>
            "unknown, not a verdict.",
        attributes: %{
          open: true,
          stage: :board,
          backdrop_url: @sample_backdrop,
          board: board(:blind_gap),
          gap_verdict: gap_verdict(:no_evidence),
          subject: @subject
        }
      },
      %Variation{
        id: :board_gap_in_theaters,
        description:
          "The calendar world (spec 2026-09-14): TMDB says the film opened and has no home " <>
            "release yet, so the verdict speaks the dates instead of the search — the receipts " <>
            "stay beneath — and the footer's primary slot is the bookmark, because the remedy " <>
            "for a title that is not out yet is the watchlist (UIDR-039).",
        attributes: %{
          open: true,
          stage: :board,
          backdrop_url: @sample_backdrop,
          board: board(:blind_gap),
          gap_verdict: gap_verdict(:in_theaters),
          subject: @subject
        }
      },
      %Variation{
        id: :board_gap_unreleased,
        description:
          "Not out anywhere yet — the opening and the home date TMDB knows, with the same " <>
            "footer.",
        attributes: %{
          open: true,
          stage: :board,
          backdrop_url: @sample_backdrop,
          board: board(:blind_gap),
          gap_verdict: gap_verdict(:unreleased),
          subject: @subject
        }
      },
      %VariationGroup{
        id: :board_gap_by_rung,
        description:
          "The empty board's remedy by the subject's rung: the tracking switches under the " <>
            "lines at every rung, off the list included — either one lists the title. At " <>
            "Auto-grab the foot's primary slot is Done, which closes the draft " <>
            "(`PlanLogic.hand_over?/2`).",
        variations:
          for rung <- [nil, :ignored, :list, :follow, :grab] do
            %Variation{
              id: rung || :off,
              attributes: %{
                open: true,
                stage: :board,
                backdrop_url: @sample_backdrop,
                board: board(:blind_gap),
                gap_verdict: gap_verdict(:in_theaters),
                subject: @subject,
                rung: rung,
                tracking: @tracking
              }
            }
          end
      },
      %Variation{
        id: :board_gap_out_movie,
        description:
          "A film that is out and has no release yet: nothing left to track, so Auto-grab " <>
            "alone — it keeps looking until a release exists.",
        attributes: %{
          open: true,
          stage: :board,
          backdrop_url: @sample_backdrop,
          board: board(:blind_gap),
          gap_verdict: gap_verdict(:rejected),
          subject: @subject,
          tracking: %{@tracking | release_ahead?: false}
        }
      },
      %Variation{
        id: :board_long_season,
        description:
          "A 26-episode season fused into one capsule — the capsule wraps inside the modal instead of overflowing it.",
        attributes: %{
          open: true,
          stage: :board,
          board: board(:long_season),
          last_activity: "3 searches · all from corpus"
        }
      },
      %Variation{
        id: :board_alternatives_open,
        description:
          "The swap picker — the panel's default :alternatives variant, a single-select list under the release row: the current assignment leads with its radio filled and a Current tag, corpus candidates follow (bait-pattern titles flagged but choosable); picking a radio swaps immediately, the header ✕ closes. Exclude stays on the release row's ✕, Search again at board level.",
        attributes: %{
          open: true,
          stage: :board,
          board: board(:ready),
          alternatives: %{
            unit_id: "story-unit-1-1",
            items: [
              %PlanBoard.Alternative{
                guid: "alt-uhd",
                title: "Sample.Show.S01.2160p.WEB-DL.x265-GROUP",
                scope_label: "Season 1 pack",
                quality: "4K",
                seeders: 12,
                size_bytes: 28_000_000_000
              },
              %PlanBoard.Alternative{
                guid: "alt-single",
                title: "Sample.Show.S01E01.1080p.WEB-DL.x264",
                scope_label: "S01E01",
                quality: "1080p",
                seeders: 41,
                size_bytes: 2_100_000_000
              },
              %PlanBoard.Alternative{
                guid: "alt-evil",
                title: "Sample.Show.S01E01.1080p.HD.X264.1080p.exe",
                scope_label: "S01E01",
                quality: "1080p",
                seeders: 999,
                size_bytes: 4_000_000,
                suspicious?: true
              }
            ]
          },
          last_activity: "9 searches · 6 from corpus"
        }
      },
      %Variation{
        id: :board_alternatives_searching,
        description:
          "Find-more in flight — the button shows progress and ignores clicks; already-known candidates stay put.",
        attributes: %{
          open: true,
          stage: :board,
          board: board(:ready),
          alternatives: %{
            unit_id: "story-unit-1-1",
            searching?: true,
            items: [
              %PlanBoard.Alternative{
                guid: "alt-single",
                title: "Sample.Show.S01E01.1080p.WEB-DL.x264",
                scope_label: "S01E01",
                quality: "1080p",
                seeders: 41,
                size_bytes: 2_100_000_000
              }
            ]
          },
          last_activity: "Searched: Sample Show S01E01 — 1 found"
        }
      },
      %Variation{
        id: :board_overlap,
        description:
          "Duplicate-data warning — a swap-picker choice left a broad pack physically containing episodes now assigned elsewhere; the CTA excludes the container and re-solves. Each release row also carries the ✕ remove affordance.",
        attributes: %{
          open: true,
          stage: :board,
          board: board(:overlap),
          gap_verdict: gap_verdict(:tv_nothing),
          last_activity: "9 searches · 6 from corpus"
        }
      },
      %Variation{
        id: :board_offer,
        description:
          "Fit-gated offer — no right-sized release for the wanted episode; the only thing covering it is an over-broad season pack, surfaced as an explicit one-click over-grab rather than auto-grabbed.",
        attributes: %{
          open: true,
          stage: :board,
          board: board(:offer),
          gap_verdict: gap_verdict(:tv_offer),
          last_activity: "11 searches · 8 from corpus"
        }
      },
      %Variation{
        id: :board_below_preference_tv,
        description:
          "The Sample Title Eb shape (UIDR-029): a season wanted at 1080p in a world that only " <>
            "has SD. One episode found at the preference, the rest available only lower — the " <>
            "verdict headline states it, the grouped row carries the one decision (Take lower " <>
            "quality for this show) with the scope note, below-preference cells read as " <>
            "info-tinted availability rather than amber gaps, and the search-progress rows sit in " <>
            "the collapsed How-we-searched disclosure.",
        attributes: %{
          open: true,
          stage: :board,
          backdrop_url: @sample_backdrop,
          board: board(:below_preference_tv),
          gap_verdict: gap_verdict(:below_preference_tv),
          search_progress: search_progress(:finished_below),
          last_activity: "24 searches · 3 indexers · live just now"
        }
      },
      %Variation{
        id: :board_lower_quality_accepted,
        description:
          "After Take lower quality: the acceptance is stored on the title (tracked from here " <>
            "on), the status area carries the accepted line with Undo, and the re-solve has " <>
            "assigned the best of what exists — no below-preference row remains.",
        attributes: %{
          open: true,
          stage: :board,
          backdrop_url: @sample_backdrop,
          board: board(:lower_quality_accepted),
          last_activity: "Re-solved from the last results — nothing re-searched"
        }
      },
      %Variation{
        id: :board_below_floor,
        description:
          "Below-floor offer (movie) — genuine releases exist but all sit below the quality " <>
            "preference, so instead of a bare \"not available\" gap the board says what exists " <>
            "and offers the picker. Grabbing one is an explicit per-title override.",
        attributes: %{
          open: true,
          stage: :board,
          board: board(:below_floor),
          last_activity: "2 searches · 62 results, none matching your quality preference"
        }
      },
      %Variation{
        id: :board_below_floor_open,
        description:
          "The below-floor picker open — known-lower candidates badge their real resolution " <>
            "(720p, DVD), an unlabeled release badges \"Quality unknown\"; no Current row " <>
            "because nothing is assigned yet.",
        attributes: %{
          open: true,
          stage: :board,
          board: board(:below_floor),
          alternatives: %{
            unit_id: "story-unit-movie",
            items: [
              %PlanBoard.Alternative{
                guid: "bf-720p",
                title: "Sample.Movie.2005.720p.WEBRip.x264-GROUP",
                scope_label: nil,
                quality: "720p",
                seeders: 9,
                size_bytes: 1_400_000_000
              },
              %PlanBoard.Alternative{
                guid: "bf-dvd",
                title: "Sample.Movie.2005.DVDRip.x264-GROUP",
                scope_label: nil,
                quality: "DVD",
                seeders: 4,
                size_bytes: 700_000_000
              },
              %PlanBoard.Alternative{
                guid: "bf-unlabeled",
                title: "Sample.Movie.2005.AMZN.WEB-DL.DDP2.0.H.264",
                scope_label: nil,
                quality: nil,
                seeders: 2,
                size_bytes: 1_000_000_000
              }
            ]
          },
          last_activity: "2 searches · 62 results, none matching your quality preference"
        }
      },
      %Variation{
        id: :error,
        description: "Targeting failed — honest dead end, one way out.",
        attributes: %{
          open: true,
          stage: :error,
          error: "Couldn't load this title from TMDB."
        }
      }
    ]
  end

  # --- fixtures -------------------------------------------------------------

  defp selection do
    %Targeting.Selection{
      tmdb_id: "246810",
      title: "Sample Show",
      tracked?: true,
      seasons: [
        %Targeting.Season{
          season_number: 1,
          episodes: [
            episode(1, 1, "Pilot", in_library?: true),
            episode(1, 2, "Earthfall", []),
            episode(1, 3, "The Signal", [])
          ]
        },
        %Targeting.Season{
          season_number: 2,
          episodes: [
            episode(2, 1, "Return", []),
            episode(2, 2, "Finale", aired?: false)
          ]
        }
      ]
    }
  end

  defp episode(season, number, label, opts) do
    %Targeting.Episode{
      season_number: season,
      episode_number: number,
      label: label,
      air_date: ~D[2020-01-01],
      aired?: Keyword.get(opts, :aired?, true),
      in_library?: Keyword.get(opts, :in_library?, false)
    }
  end

  # Boards go through the real projection, `Board.assemble/3`, over plan
  # units — the stories can never drift from the lines the app builds.
  defp board(:planning) do
    assemble(story_plan(status: "planning"), [
      found(1, 1, "pack"),
      found(1, 2, "pack"),
      unit(1, 3),
      # The user dropped this one from the plan. Pressing a cell toggles
      # it, so every cell here is an active control.
      unit(1, 4, status: "excluded"),
      unit(2, 1)
    ])
  end

  defp board(:ready) do
    assemble(story_plan(), [
      found(1, 1, "pack"),
      found(1, 2, "pack"),
      found(1, 3, "pack"),
      found(2, 1, "single"),
      unit(2, 2, status: "unfound", label: "S02E02 · Finale")
    ])
  end

  defp board(:blind_gap) do
    assemble(story_plan(title: "Sample Movie", tmdb_type: "movie"), [
      movie_unit("story-unit-movie-gap", status: "unfound")
    ])
  end

  defp board(:offer) do
    assemble(story_plan(), [
      unit(1, 3,
        status: "unfound",
        label: "S01E03 · The Signal",
        offered_guid: "s1-pack",
        offered_title: "Sample.Show.S01.COMPLETE.1080p.WEB-DL",
        offered_scope: "Season 1 pack",
        offered_size_bytes: 9_400_000_000
      )
    ])
  end

  defp board(:below_floor) do
    assemble(story_plan(id: "story-plan-movie", title: "Sample Movie", tmdb_type: "movie"), [
      movie_unit("story-unit-movie", status: "unfound", below_floor_count: 3)
    ])
  end

  defp board(:long_season) do
    assemble(
      story_plan(),
      Enum.map(1..9, &found(1, &1, "pack-s1")) ++ Enum.map(1..26, &found(2, &1, "pack"))
    )
  end

  # A swap-picker choice put S01E02 on its own 4K single while the season
  # pack still physically contains it — the pack's line carries the warning.
  defp board(:overlap) do
    assemble(story_plan(), [
      found(1, 1, "pack"),
      found(1, 2, "single-s1e2"),
      found(1, 3, "pack"),
      found(2, 1, "single")
    ])
  end

  defp board(:below_preference_tv) do
    assemble(
      story_plan(),
      Enum.map(1..8, fn episode ->
        if episode == 4,
          do: found(1, 4, "good-single"),
          else: unit(1, episode, status: "unfound", below_floor_count: 4 + rem(episode, 2))
      end)
    )
  end

  defp board(:lower_quality_accepted) do
    assemble(
      story_plan(criteria: %{"min_quality" => "any"}),
      Enum.map(1..8, &found(1, &1, "sd-singles"))
    )
  end

  defp assemble(plan, units), do: MediaCentaur.Acquisition.Plans.Board.assemble(plan, units, nil)

  defp story_plan(attrs \\ []) do
    struct!(
      %MediaCentaur.Acquisition.Plans.Plan{
        id: "story-plan",
        title: "Sample Show",
        status: "ready",
        tmdb_type: "tv",
        criteria: %{}
      },
      attrs
    )
  end

  defp unit(season, episode, attrs \\ []) do
    struct!(
      %MediaCentaur.Acquisition.Plans.PlanUnit{
        id: "story-unit-#{season}-#{episode}",
        plan_id: "story-plan",
        season_number: season,
        episode_number: episode,
        label: "S0#{season}E#{String.pad_leading(to_string(episode), 2, "0")}",
        position: season * 100 + episode,
        status: "pending"
      },
      attrs
    )
  end

  defp movie_unit(id, attrs) do
    struct!(
      %MediaCentaur.Acquisition.Plans.PlanUnit{
        id: id,
        plan_id: "story-plan",
        label: "Sample Movie",
        position: 0,
        status: "pending"
      },
      attrs
    )
  end

  # A unit the planner assigned. The release names classify as their
  # scope (`Search.ReleaseCoverage`), so the overlap story's pack really
  # contains the single it shadows.
  defp found(season, episode, guid) do
    unit(season, episode,
      status: "found",
      assigned_guid: guid,
      assigned_title: release_title(guid, season, episode),
      assigned_scope: release_scope(guid, season, episode),
      assigned_quality: if(guid == "single-s1e2", do: "2160p", else: "1080p"),
      assigned_seeders: 34,
      assigned_size_bytes: 3_100_000_000
    )
  end

  defp release_title("pack", season, _episode), do: "Sample.Show.S0#{season}.1080p.WEB-DL.x264-GRP"
  defp release_title("pack-s1", _season, _episode), do: "Sample.Show.S01.1080p.WEB-DL.x264-GRP"
  defp release_title("single-s1e2", _season, _episode), do: "Sample.Show.S01E02.2160p.WEB-DL.x265-GRP"

  defp release_title("sd-singles", season, episode),
    do: "Sample.Show.S0#{season}E0#{episode}.480p.WEB-DL.x264-GRP"

  defp release_title(_single, season, episode),
    do: "Sample.Show.S0#{season}E#{String.pad_leading(to_string(episode), 2, "0")}.1080p.WEB-DL.x264-GRP"

  defp release_scope("pack", season, _episode), do: "Season #{season} pack"
  defp release_scope("pack-s1", _season, _episode), do: "Season 1 pack"
  defp release_scope("sd-singles", _season, _episode), do: "8 singles"

  defp release_scope(_single, season, episode),
    do: "S0#{season}E#{String.pad_leading(to_string(episode), 2, "0")}"

  # Verdicts go through the real `GapVerdict.build/2` so story copy can
  # never drift from the shipped diagnosis vocabulary (UIDR-022).
  @story_now ~U[2026-08-11 12:00:00Z]

  defp search_progress(:finished_below) do
    %SearchProgressPanel.View{
      rows: [
        %SearchProgressPanel.Row{
          scope: :series,
          kind: :primary,
          state: :done,
          label: "Complete series",
          detail: "nothing usable found"
        },
        %SearchProgressPanel.Row{
          scope: :season,
          kind: :primary,
          state: :done,
          label: "Season packs",
          detail: "covered 1 episode — 7 still missing"
        },
        %SearchProgressPanel.Row{
          scope: :episode,
          kind: :primary,
          state: :done,
          label: "Individual episodes",
          detail: "nothing usable found"
        }
      ]
    }
  end

  defp gap_verdict(:searching) do
    GapVerdict.searching(%MediaCentaur.Acquisition.PlanEvents.SearchProgress{
      plan_id: "00000000-0000-0000-0000-00000000c0de",
      wanted: 6,
      steps: [
        %{scope: :series, kind: :primary, state: :done, term_count: 1, residual_after: 2},
        %{scope: :season, kind: :primary, state: :active, term_count: 4, residual_after: nil},
        %{scope: :episode, kind: :primary, state: :pending, term_count: nil, residual_after: nil}
      ]
    })
  end

  defp gap_verdict(:searching_fallback) do
    GapVerdict.searching(%MediaCentaur.Acquisition.PlanEvents.SearchProgress{
      plan_id: "00000000-0000-0000-0000-00000000c0de",
      wanted: 1,
      steps: [
        %{scope: :episode, kind: :primary, state: :done, term_count: 1, residual_after: 1},
        %{scope: :season, kind: :fallback, state: :active, term_count: 2, residual_after: nil},
        %{scope: :series, kind: :fallback, state: :pending, term_count: nil, residual_after: nil}
      ]
    })
  end

  defp gap_verdict(:below_preference_tv) do
    GapVerdict.build(tv_evidence(),
      gaps: [],
      movie?: false,
      blind_reason: nil,
      now: @story_now,
      below: %{units: 7, releases: 31},
      wanted: 8,
      covered: 1
    )
  end

  defp gap_verdict(:tv_nothing) do
    GapVerdict.build(tv_evidence(),
      gaps: ["S02E02 · Finale"],
      movie?: false,
      blind_reason: nil,
      now: @story_now
    )
  end

  defp gap_verdict(:tv_offer) do
    GapVerdict.build(tv_evidence(),
      gaps: ["S01E03 · The Signal"],
      movie?: false,
      blind_reason: nil,
      now: @story_now
    )
  end

  defp gap_verdict(:blind) do
    GapVerdict.build(nil,
      gaps: ["Sample Movie"],
      movie?: true,
      blind_reason: "no indexers are answering",
      now: @story_now
    )
  end

  defp gap_verdict(:rejected) do
    GapVerdict.build(movie_evidence(-45, 3, rejected_evidence()),
      gaps: ["Sample Movie"],
      movie?: true,
      blind_reason: nil,
      now: @story_now
    )
  end

  defp gap_verdict(:tv_rejected) do
    GapVerdict.build(series_rejected_evidence(),
      gaps: ["S02E02"],
      movie?: false,
      blind_reason: nil,
      now: @story_now
    )
  end

  defp gap_verdict(:stale) do
    GapVerdict.build(movie_evidence(-6 * 3600, 0, []),
      gaps: ["Sample Movie"],
      movie?: true,
      blind_reason: nil,
      now: @story_now
    )
  end

  defp gap_verdict(:no_evidence) do
    GapVerdict.build(nil,
      gaps: ["Sample Movie"],
      movie?: true,
      blind_reason: nil,
      now: @story_now
    )
  end

  defp gap_verdict(:in_theaters) do
    GapVerdict.build(movie_evidence(-45, 0, []),
      gaps: ["Sample Movie"],
      movie?: true,
      blind_reason: nil,
      now: @story_now,
      release_window: %ReleaseWindow{
        stage: :theatrical,
        theatrical: ~D[2026-07-24],
        digital: ~D[2026-10-14]
      }
    )
  end

  defp gap_verdict(:unreleased) do
    GapVerdict.build(nil,
      gaps: ["Sample Movie"],
      movie?: true,
      blind_reason: nil,
      now: @story_now,
      release_window: %ReleaseWindow{
        stage: :unreleased,
        theatrical: ~D[2026-10-03],
        digital: ~D[2026-12-12]
      }
    )
  end

  defp movie_evidence(age_seconds, raw_total, rejected) do
    searched_at = DateTime.add(@story_now, age_seconds, :second)

    %GapEvidence{
      searches: [
        %GapEvidence.Search{
          term: "Sample Movie 1990",
          searched_at: searched_at,
          result_count: raw_total
        },
        %GapEvidence.Search{term: "Sample Movie", searched_at: searched_at, result_count: 0}
      ],
      rejected: rejected,
      raw_total: raw_total,
      checked_at: searched_at
    }
  end

  defp tv_evidence do
    searched_at = DateTime.add(@story_now, -300, :second)

    %GapEvidence{
      searches:
        for term <- ["Sample Show", "Sample Show Season 2", "Sample Show S02E02"] do
          %GapEvidence.Search{term: term, searched_at: searched_at, result_count: 0}
        end,
      rejected: [],
      raw_total: 0,
      checked_at: searched_at
    }
  end

  defp rejected_evidence do
    [
      %GapEvidence.Rejected{
        guid: "story-other-1",
        title: "Another.Picture.1990.1080p.WEB-DL.x264",
        reason: :identity,
        quality: "1080p",
        seeders: 12,
        size_bytes: 2_100_000_000
      },
      %GapEvidence.Rejected{
        guid: "story-other-2",
        title: "Another.Picture.1990.2160p.WEB-DL.x265",
        reason: :excluded,
        quality: "4K",
        seeders: 4,
        size_bytes: 8_400_000_000
      },
      %GapEvidence.Rejected{
        guid: "story-bait",
        title: "Sample.Movie.1990.1080p.WEB-DL.x264",
        reason: :red_flag,
        quality: "1080p",
        seeders: 60,
        size_bytes: 900_000
      }
    ]
  end

  defp series_rejected_evidence do
    %{tv_evidence() | raw_total: 6, rejected: series_rejected()}
  end

  defp series_rejected do
    other_show =
      for episode <- 1..4 do
        %GapEvidence.Rejected{
          guid: "story-series-other-#{episode}",
          title: "[Group] Another Show - 0#{episode} [BD 1920x1080 x264 FLAC]",
          reason: :identity,
          quality: "1080p"
        }
      end

    other_episodes =
      for episode <- 1..2 do
        %GapEvidence.Rejected{
          guid: "story-series-special-#{episode}",
          title: "Sample.Show.S00E0#{episode}.1080p.BluRay.x265-GRP",
          reason: :coverage,
          quality: "1080p",
          size_bytes: 1_400_000_000
        }
      end

    other_show ++ other_episodes
  end

  defp series_rejected_items,
    do: MediaCentaurWeb.DownloadsLive.PlanLogic.rejected_items(series_rejected_evidence())

  defp rejected_items do
    MediaCentaurWeb.DownloadsLive.PlanLogic.rejected_items(movie_evidence(-45, 3, rejected_evidence()))
  end
end
