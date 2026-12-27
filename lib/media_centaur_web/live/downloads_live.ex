defmodule MediaCentaurWeb.DownloadsLive do
  @moduledoc """
  The Downloads page at `/downloads` (UIDR-015, amended 2026-11-02): the
  *get* stage of a title's life (UIDR-057) — release search, download
  plans, the pursuits in flight and the history of what landed. Zone
  tabs (`?zone=`) split the page into three views — **Activity**
  (default), **History** and **Release search** (UIDR-060). One tab's
  content renders at a time, and nothing hides the tab row. The
  sections, by tab:

  **Activity** — draft plans (`"drafts"`, resumable into the plan
  modal); **In flight** (`"pursuits"`): every live pursuit paired at
  render time with its torrent(s), refreshed via PubSub + queue polls;
  **Failed**, in the same zone: the downloads that gave up on something
  nobody has dealt with yet (`Pursuits.Unresolved`), each opening onto
  what was tried, with Search again and Dismiss;
  and other downloads (`"other_downloads"`): client torrents matching
  no tracked pursuit.

  **History** — the archive (`"ledger"`), THE history surface, always
  open: lifecycle filter chips (All default) + title/release search
  over the grouped terminal rows, with the calm storage foot line.

  **Release search** — the Prowlarr release search (`Search.search_box/1`,
  the `omnibox` nav zone, and `Search.search_zone/1`, its results), with
  the note that points to media search on the Search page. The session
  is `SearchSession`'s, so it survives a tab switch. The sidebar never
  remembers this tab: `zone` is a transient param while it shows, so the
  page's entry reopens on the download list.

  No capability gate on mount: without Prowlarr the page renders its
  diagnosed empty state (UIDR-034) — searching and downloading need
  Prowlarr, with the one action, Settings → Acquisition — under the
  sidebar's unconditional entry. Section honesty is enforced once, in
  `MediaCentaurWeb.DownloadsLive.View` (the page's single composition
  point) — templates never re-check capabilities. The title detail host
  stays for the plan flow's subject and the title address (`?title=`).

  See `MediaCentaur.Search.QueryExpander` for the supported brace
  syntax, `MediaCentaurWeb.DownloadsLive.Logic` for search/group
  helpers, and `MediaCentaurWeb.DownloadsLive.HistoryLogic` for the
  ledger/archive filter helpers.

  ## External-state reconciliation

  This LiveView mirrors three external sources of truth — qBittorrent's
  queue (via `QueueMonitor` polls), the in-memory `SearchSession`, and
  the `acquisition_grabs` table. Each lives behind its own PubSub
  subscription, declared in `mount/3`:

      Acquisition.subscribe()        # acquisition:updates  → grab lifecycle
      Acquisition.subscribe_queue()  # acquisition:queue    → queue snapshots
      SearchSession.subscribe() # acquisition:search   → search session

  See the matching `subscribe_*/0` functions on `MediaCentaur.Acquisition`
  for the message types each topic carries.

  ### Optimistic UI + snapshot reconciliation pattern

  Snapshots from `QueueMonitor` are **authoritative** — every poll
  overwrites `active_queue`. User actions that mutate external state
  (cancel, future pause/resume) cannot just `assign(socket, ...)` and
  walk away: the next snapshot will undo the local change while the
  external system is still propagating.

  The convention is:

  1. Apply the change optimistically to the local socket assign.
  2. Record the in-flight intent in a `pending_*` map keyed by item id
     with a monotonic timestamp.
  3. In the snapshot handler, run the snapshot through a pure helper
     (`Logic.apply_pending_cancels/3` is the canonical example) that
     filters out items whose intent is still pending and ages out
     expired entries. The grace window is short enough that a *failed*
     mutation surfaces visibly rather than ghosting forever.
  4. Trigger `Acquisition.poll_queue_now/0` so reconciliation is fast,
     not "wait for the next 5s tick".

  Adding a new mutating action against an external mirror? Repeat this
  shape — the bug class is "the snapshot blew away the optimistic
  change", and the antidote is a pending-state map + a pure filter.
  """

  use MediaCentaurWeb, :live_view
  use MediaCentaurWeb.Live.TitleDetailHost
  use MediaCentaurWeb.Live.PlanHost
  use MediaCentaurWeb.Live.SpoilerFreeAware

  require MediaCentaur.Log, as: Log

  alias MediaCentaur.Acquisition
  alias MediaCentaur.Acquisition.QueueMatcher
  alias MediaCentaur.Acquisition.Pursuits
  alias MediaCentaur.Acquisition.Pursuits.Pursuit

  alias MediaCentaur.Acquisition.Pursuits.Commands.RequestDecision

  alias MediaCentaur.Acquisition.Pursuits.Events, as: PursuitEvents
  alias MediaCentaur.Acquisition.TargetEvents
  require PursuitEvents
  require TargetEvents
  alias MediaCentaur.Acquisition.ViewModels

  alias MediaCentaur.Acquisition.ViewModels.{
    Alternative,
    PursuitWithDownload,
    SearchOutage
  }

  alias MediaCentaur.Capabilities
  alias MediaCentaur.Features
  alias MediaCentaurWeb.Components.FeatureOff

  alias MediaCentaurWeb.DownloadsLive.{
    HistoryLogic,
    Logic,
    OrphanQueue,
    Search,
    SearchSession
  }

  alias MediaCentaur.Settings.Preferences.PlanningMode
  alias MediaCentaurWeb.Live.ArmGesture
  alias MediaCentaurWeb.Live.Subscriptions
  alias MediaCentaurWeb.Live.TitleDetailHost
  alias MediaCentaur.TMDB.Title

  alias MediaCentaur.Acquisition.{PlanEvents, Plans}
  alias MediaCentaurWeb.Components.Downloads.Ledger
  alias MediaCentaurWeb.Components.DetailPanel
  alias MediaCentaurWeb.DownloadsLive.View
  alias MediaCentaurWeb.Live.PlanFlow
  alias MediaCentaurWeb.Live.PlanHost
  alias MediaCentaurWeb.Live.PlanQuery
  alias MediaCentaurWeb.Live.ReviewModal

  alias MediaCentaur.Storage

  alias MediaCentaur.IntegrationAvailability
  alias MediaCentaur.Search.IndexerHealth

  alias MediaCentaurWeb.Components.Acquisition.{
    ConnectivityBadge,
    DownloadStorage,
    NeedsAttention,
    PursuitGroup,
    PursuitModal,
    PursuitRow
  }

  @decision_prompt "Pick an alternative release."

  # Fast enough that the free-space number stays honest while grabs are
  # actively landing on disk. The probe is a handful of statvfs calls on an
  # owned async task, and the timer only exists while someone has this page
  # open — the faster cadence costs nothing when nobody is watching.
  @storage_refresh_ms 30_000

  @impl true
  def mount(_params, _session, socket) do
    socket = assign(socket, page_title: "Downloads")

    # No capability redirect: the page renders without Prowlarr as its gap
    # state. Capability gating is render-level, enforced once inside
    # `View.build/1`. Acquisition topics are subscribed only when there's
    # an indexer to hear from (re-checked in `:capabilities_changed` for
    # mid-session setup).
    prowlarr? = acquiring?(socket)

    socket =
      [IntegrationAvailability]
      |> Enum.reduce(socket, &Subscriptions.subscribe(&2, &1))
      |> then(&if(prowlarr?, do: subscribe_acquisition(&1), else: &1))

    today = Date.utc_today()

    {:ok,
     maybe_start_storage(
       assign(socket,
         loaded?: false,
         subscribed_acquisition?: prowlarr? and connected?(socket),
         today: today,
         view: %View{},
         loaded_history_params: nil,
         storage_drives: [],
         search_health: IndexerHealth.cached(),
         search_outage: SearchOutage.reason(),
         client_health: Acquisition.client_health(),
         search_session: %SearchSession{},
         active_queue: [],
         queue_connectivity: :initializing,
         queue_last_success_at: nil,
         queue_loaded?: false,
         pending_cancels: %{},
         history_filter: :failed,
         history_search: "",
         history_rows: [],
         history_limit: HistoryLogic.page_size(),
         history_week_only?: true,
         history_has_older?: false,
         pursuit_rows: [],
         failed_rows: [],
         pursuits_reload_timer: nil,
         reload_timer: nil,
         selected_pursuit_id: nil,
         history_shown: 0,
         pursuit_detail: nil,
         alternatives_fetches_in_flight: MapSet.new(),
         plan_drafts: []
       )
     )}
  end

  defp subscribe_acquisition(socket) do
    socket
    |> Subscriptions.subscribe(Acquisition)
    |> Subscriptions.subscribe({Acquisition, :subscribe_queue})
    |> Subscriptions.subscribe(SearchSession)
  end

  defp subscribe_acquisition_once(socket) do
    if socket.assigns.subscribed_acquisition? or not connected?(socket) do
      socket
    else
      socket |> subscribe_acquisition() |> assign(subscribed_acquisition?: true)
    end
  end

  # First-render data load — runs on BOTH the disconnected (static) and
  # connected renders so the first paint already carries the search
  # session, pursuit rows, and ledger, never an empty-state flash. Desktop
  # first-paint correctness (see AGENTS.md → LiveView callbacks): the reads
  # are all local, so there is no traffic-scaling reason to defer them. Do
  # not re-add a `connected?` gate. The `Acquisition.queue_state/0` read is
  # `:persistent_term` — microsecond — and safe without a client.
  defp ensure_loaded(socket) do
    if socket.assigns.loaded? do
      socket
    else
      socket
      |> assign_queue_from_state(Acquisition.queue_state())
      |> load_acquisition()
      |> build_view()
      |> assign(:loaded?, true)
    end
  end

  # Synchronous first-render load of the four initial reads (search
  # session, download-client capability, active pursuit rows, history
  # rows). All local; running them inline keeps the first paint correct.
  # The activity card's "Open SABnzbd/qBittorrent" link on error states
  # — resolved here rather than in the pure status VM because it reads
  # live client config.
  defp pursuit_client_url(%{status: %{download: %{protocol: protocol}}})
       when protocol in [:torrent, :usenet], do: MediaCentaur.Downloads.client_web_url(protocol)

  defp pursuit_client_url(_detail), do: nil

  # Storage headroom loads off the mount path (measure_all shells out to
  # `df`, which can stall on sleeping media dirs) via owned async (ADR-049,
  # MC0019) — cancelled with the LiveView, awaitable in tests. The static
  # HTTP render ships `storage_drives: []` (StorageBar renders nothing) and
  # the connected render fills it in. The periodic refresh keeps the figure
  # honest as downloads land.
  defp maybe_start_storage(socket) do
    # Storage headroom answers "do I have room for this grab?" — without an
    # indexer nothing grabs, so the page without one skips the df loop.
    if connected?(socket) and acquiring?(socket) do
      Process.send_after(self(), :refresh_storage, @storage_refresh_ms)
      start_async_storage(socket)
    else
      socket
    end
  end

  # Whether the page has anything to read: the feature on (ADR-081) and
  # an indexer ready. Off, the page is the feature's off state and reads
  # nothing, as it reads nothing without Prowlarr.
  defp acquiring?(socket), do: :acquisition in socket.assigns.features and Capabilities.prowlarr_ready?()

  defp start_async_storage(socket) do
    socket
    |> start_async(:acquisition_storage, fn ->
      # Only drives a download can land on — a DB/image-cache-only drive can't
      # answer "do I have room for this grab?" (see DownloadStorage.media_dir_drives/1).
      DownloadStorage.media_dir_drives(Storage.measure_all())
    end)
    |> start_async_indexer_health()
  end

  # Two cheap Prowlarr reads (roster + back-offs) — the Needs attention
  # section's search card and the plan banner's honesty (UIDR-016) —
  # while Prowlarr is up. While it is down `current/0` returns the
  # probe's last observation and asks nobody.
  defp start_async_indexer_health(socket) do
    start_async(socket, :indexer_health, fn -> IndexerHealth.current() end)
  end

  # Acquisition reads only exist when an indexer is configured — without one
  # the empty mount defaults are already the honest state, and `View.build/1`
  # keeps the operational sections empty regardless.
  defp load_acquisition(socket) do
    if acquiring?(socket) do
      session = SearchSession.current()

      load_history(
        assign(socket,
          search_session: session,
          download_client_ready: Capabilities.download_client_ready?(),
          plan_drafts: load_drafts(),
          pursuit_rows: Pursuits.list_active_rows(),
          failed_rows: Pursuits.list_unresolved_rows()
        )
      )
    else
      socket
    end
  end

  # The History archive reloads with the active rows — a pursuit leaving
  # the active list is exactly the moment it enters the archive, and, when
  # it gave up, the Failed group.
  defp load_pursuit_rows(socket) do
    socket
    |> assign(
      pursuit_rows: Pursuits.list_active_rows(),
      failed_rows: Pursuits.list_unresolved_rows()
    )
    |> load_history()
  end

  # Rebuild the composed page view from current assigns. Every mutation of
  # a View input (pursuit rows, drafts) funnels through here — one
  # composition point, one rebuild path.
  defp build_view(socket) do
    view =
      View.build(%{
        pursuit_rows: socket.assigns.pursuit_rows,
        failed_rows: socket.assigns.failed_rows,
        drafts: socket.assigns.plan_drafts,
        prowlarr_ready?: acquiring?(socket)
      })

    assign(socket, view: view)
  end

  # --- TitleDetailHost ---

  # What this page alone holds is in memory: the open plan's subject (its
  # board's bookmark) — a TMDB title nothing has recorded yet. A tracked
  # title is on the ladder, so the host finds its snapshot by identity. No
  # facts of its own.
  @impl TitleDetailHost
  def page_facts(socket, ref, _params), do: {known_title(socket, ref), %{}}

  defp known_title(socket, ref) do
    case PlanHost.subject(socket) do
      %Title{} = subject -> if Title.ref(subject) == ref, do: subject
      nil -> nil
    end
  end

  @impl TitleDetailHost
  def overlay_path(socket, query),
    do: downloads_path(socket, Map.new(query, fn {key, value} -> {to_string(key), value} end))

  # A download that has started — approved here, or begun under
  # auto-select from the picker or the title detail — is the end of the
  # person's involvement: the pursuit runs on its own. Land on Activity,
  # where its in-flight row is, rather than opening a second modal over
  # someone who just finished a task; the one patch drops whichever modal
  # was up.
  @impl TitleDetailHost
  def download_started(socket), do: push_patch(socket, to: Logic.zone_path(:activity))

  # Fetches one row past the window so `history_has_older?` is a fact
  # about the archive, not a guess — search/filter narrow in SQL over
  # the whole terminal table, the limit only bounds what renders. The
  # first window is additionally time-boxed, adaptively
  # (`HistoryLogic.adaptive_window/2` — week, widening while sparse);
  # the first Show older lifts the time box, later ones widen the
  # count window.
  defp compute_history_rows(history_filter, history_search, history_limit, week_only?, today) do
    rows =
      history_filter
      |> HistoryLogic.list_rows_filter()
      |> Pursuits.list_rows(search: history_search, limit: history_limit + 1)

    windowed = Enum.take(rows, history_limit)
    beyond_count? = length(rows) > history_limit

    if week_only? do
      {kept, trimmed_any?} = HistoryLogic.adaptive_window(windowed, today)
      {kept, trimmed_any? or beyond_count?}
    else
      {windowed, beyond_count?}
    end
  end

  # QueueMonitor pre-filters completed items, but defend in depth: an
  # unconfigured client returns [], a future driver may differ.
  # Pending-cancel suppression is applied here so EVERY snapshot pass
  # (initial load + every QueueMonitor broadcast) honours the user's
  # in-flight cancellations — see Logic.apply_pending_cancels/3.
  #
  # Connectivity arrives pre-graded on the snapshot (the QueueMonitor
  # owns it — see MediaCentaur.Downloads.Connectivity); this LiveView
  # never re-derives client health from snapshot age.
  defp assign_queue_from_state(socket, %MediaCentaur.Downloads.QueueState{} = state) do
    active = Enum.reject(state.items, &(&1.state == :completed))

    {visible, pending_cancels} =
      Logic.apply_pending_cancels(
        active,
        socket.assigns.pending_cancels,
        System.monotonic_time(:second)
      )

    assign(socket,
      active_queue: visible,
      queue_connectivity: state.connectivity,
      queue_last_success_at: state.last_successful_poll_at,
      pending_cancels: pending_cancels,
      queue_loaded?: true
    )
  end

  # `?search=…` / `?filter=…` restore the archive's filter state (the
  # pursuit-modal path helper always carries them).
  @impl true
  def handle_params(params, _uri, socket) do
    was_loaded? = socket.assigns.loaded?

    socket =
      socket
      # Filter assigns first so the async task in `ensure_loaded/1`
      # snapshots the URL-driven filter state when it computes the
      # first `history_rows`. On subsequent handle_params (loaded?=true)
      # the sync `load_history/1` path picks up the new filters.
      |> assign(
        history_search: Map.get(params, "search", ""),
        history_filter: HistoryLogic.parse_filter(Map.get(params, "filter"))
      )
      |> ensure_loaded()
      |> assign_zone(params)
      |> maybe_load_history(was_loaded?)
      |> apply_pursuit_modal_params(params)

    {:noreply, socket}
  end

  # The zone tabs (Activity | History) are URL state (UIDR-015): Activity
  # is the bare path, History names itself.
  defp assign_zone(socket, params), do: assign(socket, zone: Logic.parse_zone(params["zone"]))

  # First load: `ensure_loaded/1` already computed history_rows with the
  # URL-snapshot filter values. Mid-session param changes fall through to
  # the sync reload below.
  defp maybe_load_history(socket, false), do: socket

  defp maybe_load_history(socket, true) do
    # Pursuit-modal patches carry filter/search params too — only a real
    # change earns the re-read. A real change also resets the window: a
    # new filter or needle is a new view of the archive, not page N of
    # the old one.
    if {socket.assigns.history_filter, socket.assigns.history_search} ==
         socket.assigns[:loaded_history_params] do
      socket
    else
      socket
      |> assign(history_limit: HistoryLogic.page_size(), history_week_only?: true)
      |> load_history()
    end
  end

  # Drives the pursuit detail modal off the `?selected=<pursuit_id>` URL
  # param so the modal participates in browser history — back/forward
  # closes/opens, refresh preserves state, and the URL is shareable.
  defp apply_pursuit_modal_params(socket, %{"selected" => id}) when is_binary(id) and id != "" do
    if id == socket.assigns.selected_pursuit_id do
      socket
    else
      socket
      |> assign(selected_pursuit_id: id, history_shown: 0)
      |> load_pursuit_detail()
    end
  end

  defp apply_pursuit_modal_params(socket, _params) do
    if socket.assigns.selected_pursuit_id == nil do
      socket
    else
      assign(socket, selected_pursuit_id: nil, pursuit_detail: nil)
    end
  end

  # Path back to the page keeping the zone tab (default zone = clean
  # URL) — every modal open/close patch routes through this so leaving
  # a modal never dumps the user on a different tab.
  defp downloads_path(socket, params) do
    params =
      if socket.assigns.zone == :activity,
        do: params,
        else: Map.put(params, "zone", Logic.zone_param(socket.assigns.zone))

    case URI.encode_query(params) do
      "" -> "/downloads"
      query -> "/downloads?" <> query
    end
  end

  # Builds a path back to `/downloads` preserving the archive filter/search
  # so the modal open/close doesn't reset the user's surrounding view.
  # Overrides are merged last and `nil`-valued keys remove the param.
  defp build_pursuit_modal_path(socket, overrides) do
    base = %{
      "search" => socket.assigns.history_search,
      "filter" => to_string(socket.assigns.history_filter),
      "zone" => Logic.zone_param(socket.assigns.zone)
    }

    merged =
      base
      |> Map.merge(stringify_overrides(overrides))
      |> Enum.reject(fn {_k, v} -> v in [nil, ""] end)

    case merged do
      [] -> "/downloads"
      params -> "/downloads?" <> URI.encode_query(params)
    end
  end

  defp stringify_overrides(overrides) do
    Map.new(overrides, fn
      {k, nil} when is_atom(k) -> {to_string(k), nil}
      {k, v} when is_atom(k) -> {to_string(k), to_string(v)}
      {k, v} -> {k, v}
    end)
  end

  @impl true
  def render(assigns) do
    # Derive once per render — these values are read in multiple places
    # (the search-button spinner, the bulk-retry footer, etc.) and were
    # being recomputed two-to-three times per render.
    #
    # `paired_rows` and `orphan_queue` pair pursuits with their live
    # torrents at render time so the DB-backed `@pursuit_rows` doesn't
    # rebuild on every queue snapshot. The pairing is a pure helper —
    # see `QueueMatcher.match/2`.
    {paired_rows, orphan_queue} = QueueMatcher.match(assigns.view.in_flight, assigns.active_queue)

    # Partition the unified `[PursuitWithDownload]` list at render time:
    # - `download_cards` keeps the full 2-row card with progress footer
    #   for every pursuit that has a paired torrent.
    # - `active_compact` are the unpaired pursuits — fed through
    #   `Logic.group_pursuit_rows/2` so 7 episodes of the same show in
    #   the same state collapse into one group row.
    # History rows always go through the grouping path (no downloads
    # paired in that zone).
    {download_cards, undownloaded_pwd} =
      Enum.split_with(paired_rows, fn %PursuitWithDownload{downloads: downloads} ->
        downloads != []
      end)

    active_compact =
      Logic.group_pursuit_rows(
        Enum.map(undownloaded_pwd, & &1.row),
        assigns.disclosures
      )

    failed_compact = Logic.group_pursuit_rows(assigns.view.failed, assigns.disclosures)

    history_sections =
      assigns.history_rows
      |> Logic.group_pursuit_rows(assigns.disclosures)
      |> HistoryLogic.section_entries(assigns.today)

    assigns =
      assigns
      |> Phoenix.Component.assign(:any_loading?, Logic.any_loading?(assigns.search_session.groups))
      |> Phoenix.Component.assign(:timeout_terms, Logic.timeout_terms(assigns.search_session.groups))
      |> Phoenix.Component.assign(:paired_rows, paired_rows)
      |> Phoenix.Component.assign(:download_cards, download_cards)
      |> Phoenix.Component.assign(:active_compact, active_compact)
      |> Phoenix.Component.assign(:failed_compact, failed_compact)
      |> Phoenix.Component.assign(:history_sections, history_sections)
      |> Phoenix.Component.assign(:orphan_queue, orphan_queue)
      |> Phoenix.Component.assign(:storage_mode, DownloadStorage.display_mode(assigns.storage_drives))
      |> Phoenix.Component.assign(
        :telemetry_age,
        Logic.telemetry_age_label(assigns.queue_connectivity, assigns.queue_last_success_at)
      )
      # Honest empty tabs: one quiet line instead of a void. Activity is
      # empty when none of its sections (drafts, in-flight, failed, other
      # downloads, the connect-a-client hint) will render; History mirrors
      # the ledger's own render gate.
      |> Phoenix.Component.assign(
        :activity_empty?,
        assigns.view.drafts == [] and paired_rows == [] and active_compact == [] and
          failed_compact == [] and orphan_queue == [] and assigns.download_client_ready
      )

    ~H"""
    <Layouts.app
      profile={@profile}
      profiles={@profiles}
      viewing_layer={assigns[:viewing_layer]}
      features={@features}
      flash={@flash}
      current_path="/downloads"
      full_width
      badges={assigns[:badges] || %MediaCentaurWeb.ShellBadges.Counts{}}
    >
      <:overlays>
        <PlanHost.overlay plan={@plan} disclosures={@disclosures} armed_gesture={@armed_gesture} />
        <PursuitModal.pursuit_modal
          open={@selected_pursuit_id != nil}
          pursuit_id={@selected_pursuit_id}
          header={@pursuit_detail && @pursuit_detail.header}
          status={@pursuit_detail && @pursuit_detail.status}
          timeline={@pursuit_detail && @pursuit_detail.timeline}
          unit_board={@pursuit_detail && @pursuit_detail.unit_board}
          disclosures={@disclosures}
          history_shown={@history_shown}
          decision_card={@pursuit_detail && @pursuit_detail.decision_card}
          withdrawal={@pursuit_detail && @pursuit_detail.withdrawal}
          client_url={pursuit_client_url(@pursuit_detail)}
          not_found?={(@pursuit_detail && @pursuit_detail.not_found?) || false}
          cancel_armed={
            @selected_pursuit_id != nil and
              ArmGesture.armed?(@armed_gesture, "cancel_pursuit", @selected_pursuit_id)
          }
          on_dismiss={if(View.failed?(@view, @selected_pursuit_id), do: "dismiss_pursuit")}
        />
        <%!-- Before the detail: the input system takes the first open
              [data-detail-mode=modal] in DOM order as the active overlay, so the
              raised Review modal must precede the detail it opens over. --%>
        <ReviewModal.review_modal state={@review} armed_gesture={@armed_gesture} />
        <DetailPanel.detail_panel
          detail={@title_detail}
          state={@modal_state}
          armed_gesture={@armed_gesture}
          today={@today}
          review?={:social in @features}
          spoiler_free={@spoiler_free}
          letterboxd?={:letterboxd in @features}
          tmdb_ready={@tmdb_ready}
          finished_id={@finished_id}
        />
      </:overlays>
      <FeatureOff.feature_off
        :if={:acquisition not in @features}
        id="downloads-off"
        feature={Features.get(:acquisition)}
      />
      <%!-- data-nav-default-zone names the LAYOUT KEY in input config.js
            (like `library`/`home`), not a context within it — the nav graph
            is built from this value. --%>
      <div
        :if={:acquisition in @features}
        class="relative"
        data-page-behavior="downloads"
        data-nav-default-zone="downloads"
        data-nav-transient-params={Logic.transient_params(@zone)}
      >
        <%!-- The calm ramp gives this search-first page the same quiet depth
              as Settings/Status: it opens on a bare input with no dense block
              to cover the standard ramp's harder edge. --%>
        <div class="page-side-dim page-side-dim-calm" aria-hidden="true"></div>

        <%!-- No page header: the search input IS the page's headline (its
              placeholder carries the prompt), so a title above it read as
              a second, redundant heading. The sidebar carries orientation.

              Width model: the page is full-bleed (like home/library); the
              content column runs max-w-6xl — one axis, density thinning
              downward: the search box, the operational in-flight band,
              then the bookkeeping (ledger, other downloads) at the bottom.
              Centered, not left-anchored: on media-center-wide screens a
              left-hugging column strands the right half of the display. --%>
        <div class="relative z-[1] max-w-6xl mx-auto space-y-8 pt-10">
          <%!-- Without an indexer there is nothing to search, plan or
                download: the page says what is missing and the one action
                (UIDR-034), under the sidebar's unconditional entry. --%>
          <.empty_state
            :if={!@prowlarr_ready}
            id="downloads-empty"
            icon="hero-arrow-down-tray"
            headline="Connect Prowlarr to search and download"
          >
            Release search, download plans and the history of what landed appear here once
            Prowlarr and a download client pass their connection tests.
            <:action>
              <.button variant="primary" size="sm" navigate={~p"/settings?section=acquisition"}>
                Set up acquisition
              </.button>
            </:action>
          </.empty_state>

          <%!-- Zone tabs (UIDR-015, UIDR-060): the page's three views. The
                row always shows while Prowlarr is ready; one tab's content
                renders at a time. --%>
          <div
            :if={@prowlarr_ready}
            data-nav-zone="zone-tabs"
            class="flex items-center justify-center gap-8 max-compact:gap-2"
          >
            <.zone_tab
              zone={:activity}
              active_zone={@zone}
              label="Activity"
              count={length(@download_cards) + length(@active_compact)}
            />
            <.zone_tab zone={:history} active_zone={@zone} label="History" />
            <.zone_tab zone={:release_search} active_zone={@zone} label="Release search" />

            <%!-- Heads up rides the tab row as its quiet third slot
                  (UIDR-016): one severity-tinted glyph next to the tabs
                  — a far-edge anchor orphans it on wide viewports —
                  details on hover/focus, absent while healthy. Inside
                  the zone-tabs nav zone so left/right reaches it from
                  the couch. --%>
            <NeedsAttention.needs_attention
              :if={NeedsAttention.visible?(@storage_mode, @search_health, @client_health)}
              drives={if(@storage_mode == :card, do: @storage_drives, else: [])}
              search_health={@search_health}
              client_health={@client_health}
            />
          </div>

          <Search.search_box
            :if={@prowlarr_ready && @zone == :release_search}
            session={@search_session}
            any_loading?={@any_loading?}
          />

          <%!-- The search answers flat, in its tab (UIDR-014, UIDR-060): the
                result groups below the box. No floating overlays — clearing
                the query is the one dismissal. --%>
          <Search.search_zone
            :if={@prowlarr_ready && @zone == :release_search}
            session={@search_session}
            any_loading?={@any_loading?}
            timeout_terms={@timeout_terms}
          />

          <section
            :if={@view.drafts != [] && @prowlarr_ready && @zone == :activity}
            data-nav-zone="drafts"
            class="space-y-3"
          >
            <h2 class="text-xs font-medium uppercase tracking-wider text-base-content/55">
              Draft plans
            </h2>
            <div class="grid grid-cols-1 gap-2">
              <%!-- The whole banner is the click target — resuming the
                    plan is the row's only verb, so it needs no inner
                    button to hunt for. --%>
              <button
                :for={draft <- @view.drafts}
                type="button"
                id={"plan-draft-#{draft.id}"}
                class="identity-banner flex items-center gap-3 px-4 py-3 w-full text-left cursor-pointer transition-[filter] hover:brightness-110"
                style={"--banner-hue: #{banner_hue(draft.title)}"}
                phx-click="resume_plan"
                phx-value-id={draft.id}
                data-nav-item
                tabindex="0"
              >
                <%!-- Cached tracking artwork wears the banner; the hue
                      gradient stays underneath as the no-artwork look.
                      Same left-weighted scrim recipe as the banner's own
                      background so the title stays legible. --%>
                <img
                  :if={draft.backdrop_url}
                  src={sized_image_url(draft.backdrop_url, 1920)}
                  alt=""
                  aria-hidden="true"
                  class="absolute inset-0 h-full w-full object-cover pointer-events-none"
                  loading="eager"
                  decoding="sync"
                />
                <div
                  :if={draft.backdrop_url}
                  aria-hidden="true"
                  class="absolute inset-0 pointer-events-none image-scrim-r"
                >
                </div>
                <span class="absolute top-2 left-3 text-[10px] uppercase tracking-wider text-base-content/55 z-[1]">
                  Draft
                </span>
                <div class="min-w-0 flex-1 pt-3 relative z-[1]">
                  <p class="identity-logotype truncate text-base leading-tight">{draft.title}</p>
                  <p class="text-xs text-info/90 mt-1 text-on-image">
                    {Logic.draft_status_line(draft)}
                  </p>
                </div>
                <.icon
                  name="hero-chevron-right-mini"
                  class="size-5 flex-shrink-0 text-base-content/40 relative z-[1]"
                />
              </button>
            </div>
          </section>

          <p
            :if={@prowlarr_ready and !@download_client_ready and @zone == :activity}
            class="scrim-surface rounded-xl px-4 py-3 text-center text-sm text-base-content/55"
          >
            Connect a download client in
            <.link navigate="/settings?section=acquisition" class="link link-primary">
              Settings
            </.link>
            to see each download's job as it moves.
          </p>

          <%!-- One zone for the downloads a person follows from here: those
                in flight, then those that gave up and wait to be dealt with. --%>
          <section
            :if={
              (@paired_rows != [] || @failed_compact != []) && @prowlarr_ready && @zone == :activity
            }
            data-nav-zone="pursuits"
            class="space-y-3"
          >
            <div :if={@paired_rows != []} class="flex items-center justify-between gap-3">
              <h2 class="text-xs font-medium uppercase tracking-wider text-base-content/55">
                In flight
              </h2>
              <div :if={@download_client_ready} class="flex items-center gap-2">
                <ConnectivityBadge.connectivity_badge connectivity={@queue_connectivity} />
                <span
                  :if={!@queue_loaded?}
                  class="loading loading-spinner loading-xs text-base-content/30"
                ></span>
              </div>
            </div>
            <div :if={@paired_rows != []} class="grid grid-cols-1 gap-2">
              <PursuitRow.pursuit_row
                :for={
                  %PursuitWithDownload{
                    row: row,
                    download: download,
                    queue_item_id: qid,
                    downloads: downloads
                  } <-
                    @download_cards
                }
                vm={row}
                download={download}
                downloads={downloads}
                queue_item_id={qid}
                cancel_armed_id={ArmGesture.armed_target(@armed_gesture, "cancel_download")}
                telemetry_age={@telemetry_age}
              />
              <.grouped_compact_rows entries={@active_compact} />
            </div>
            <div :if={@failed_compact != []} data-component="failed-downloads" class="space-y-3">
              <h2 class={[
                "text-xs font-medium uppercase tracking-wider text-base-content/55",
                @paired_rows != [] && "pt-5"
              ]}>
                Failed
              </h2>
              <div class="grid grid-cols-1 gap-2">
                <.grouped_compact_rows entries={@failed_compact} />
              </div>
            </div>
          </section>

          <Ledger.ledger
            :if={@prowlarr_ready && @zone == :history}
            sections={@history_sections}
            filter={@history_filter}
            search={@history_search}
            has_older?={@history_has_older?}
            storage_drives={if(@storage_mode == :calm, do: @storage_drives, else: [])}
          />

          <OrphanQueue.orphan_zone
            :if={@prowlarr_ready && @zone == :activity}
            items={@orphan_queue}
            cancel_armed_id={ArmGesture.armed_target(@armed_gesture, "cancel_download")}
          />

          <p
            :if={@prowlarr_ready && @zone == :activity && @activity_empty?}
            data-component="zone-empty"
            class="py-10 text-center text-sm text-base-content/55"
          >
            Nothing in flight — approved plans and their downloads appear here.
            Find something to watch on <.link navigate={~p"/search"} class="link link-primary">Search</.link>.
          </p>
        </div>
      </div>
    </Layouts.app>
    """
  end

  attr :zone, :atom, required: true, values: [:activity, :history, :release_search]
  attr :active_zone, :atom, required: true, doc: "The page's current zone — styles the active tab."
  attr :label, :string, required: true

  attr :count, :integer,
    default: nil,
    doc: "Live tally on the tab (Activity's in-flight count) — hidden at zero."

  defp zone_tab(assigns) do
    ~H"""
    <%!-- Deliberately NO data-nav-zone-value: that attribute makes the
          active tab name the input system's LAYOUT key (the library
          page's mechanism). These are content tabs inside the single
          `downloads` layout — the candidate lists route around whichever
          zones the active tab renders. --%>
    <a
      class={["zone-tab whitespace-nowrap", @zone == @active_zone && "zone-tab-active"]}
      data-nav-item
      tabindex="0"
      phx-click="switch_zone"
      phx-value-zone={@zone}
    >
      {@label}<span :if={@count && @count > 0} class="ml-1.5 text-xs text-base-content/55">{@count}</span>
    </a>
    """
  end

  # ---------------------------------------------------------------------------
  # Events
  # ---------------------------------------------------------------------------

  @impl true
  def handle_event("query_change", %{"query" => query}, socket) do
    session = SearchSession.set_query_preview(query)
    {:noreply, assign(socket, search_session: session)}
  end

  def handle_event("submit_search", %{"query" => query}, socket) do
    if socket.assigns.search_session.grabbing? do
      {:noreply, socket}
    else
      session = SearchSession.set_query_preview(query)

      session =
        case SearchSession.start_search(query) do
          {:ok, %{session: started}} ->
            started

          {:error, _} ->
            session
        end

      {:noreply, assign(socket, search_session: session)}
    end
  end

  def handle_event("retry_search", %{"term" => term}, socket) do
    {:noreply, assign(socket, search_session: retry_terms(socket, [term]))}
  end

  def handle_event("retry_all_timeouts", _params, socket) do
    terms = Logic.timeout_terms(socket.assigns.search_session.groups)
    {:noreply, assign(socket, search_session: retry_terms(socket, terms))}
  end

  # Dismiss the release-search session entirely — the subtle "Clear search"
  # affordance, so a stale or interrupted search doesn't linger as a dead-end.
  def handle_event("clear_search", _params, socket) do
    {:noreply, assign(socket, search_session: SearchSession.clear())}
  end

  def handle_event("toggle_group", %{"term" => term}, socket) do
    session = SearchSession.toggle_group(term)
    {:noreply, assign(socket, search_session: session)}
  end

  def handle_event("select_result", %{"term" => term, "guid" => guid}, socket) do
    session =
      case Map.get(socket.assigns.search_session.selections, term) do
        ^guid -> SearchSession.clear_selection(term)
        _ -> SearchSession.set_selection(term, guid)
      end

    {:noreply, assign(socket, search_session: session)}
  end

  # Cancelling a download loses its progress: the arm gesture (MC0027
  # tier 2), aimed at the one download.
  def handle_event("cancel_download", %{"id" => id, "title" => title}, socket) do
    case ArmGesture.press(socket, "cancel_download", id) do
      {:armed, socket} -> {:noreply, socket}
      {:fire, socket} -> {:noreply, cancel_download(socket, id, title)}
    end
  end

  # ---------------------------------------------------------------------------
  # Plan flow (UIDR-014) — URL-driven, refresh-safe by construction. The
  # address is `PlanQuery`'s: `plan=new&tmdb_id=…&tmdb_type=…[&mode=…]`
  # opens targeting; `plan=<id>` opens the durable draft's board.
  # ---------------------------------------------------------------------------

  # Zone-tab switching is a URL patch (UIDR-015) — the default zone
  # keeps a clean URL so data-nav-remember doesn't pin a stale param.
  def handle_event("switch_zone", %{"zone" => zone}, socket)
      when zone in ~w(activity history release_search) do
    {:noreply, push_patch(socket, to: Logic.zone_path(String.to_existing_atom(zone)))}
  end

  def handle_event("resume_plan", %{"id" => plan_id}, socket) do
    {:noreply, PlanHost.open_plan(socket, PlanQuery.board(plan_id))}
  end

  # History's Show more: one more page of the older runs (`Timeline.page/0`).
  def handle_event("show_more_history", _params, socket) do
    shown = socket.assigns.history_shown + MediaCentaur.Acquisition.ViewModels.Timeline.page()
    {:noreply, assign(socket, history_shown: shown)}
  end

  def handle_event("grab_selected", _params, socket) do
    selections = socket.assigns.search_session.selections

    if map_size(selections) == 0 do
      {:noreply, socket}
    else
      # Keep the expanded term with its picked result — the batch
      # collapses into one composite pursuit whose units each carry
      # their term as the concrete search query (ADR-055).
      picks =
        selections
        |> Enum.map(fn {term, guid} ->
          case Logic.find_result(socket.assigns.search_session.groups, guid) do
            nil -> nil
            result -> %{term: term, result: result}
          end
        end)
        |> Enum.reject(&is_nil/1)

      session = SearchSession.set_grabbing(true)
      send(self(), {:run_grabs, picks})
      {:noreply, assign(socket, search_session: session)}
    end
  end

  # History-zone events (filter, search). Row-level cancel / re-arm
  # actions are gone — rows are passive and clicking one opens the
  # pursuit modal where Cancel / Change target live.

  def handle_event("set_history_filter", %{"choice" => filter}, socket) do
    {:noreply,
     socket
     |> assign(
       history_filter: HistoryLogic.parse_filter(filter),
       history_limit: HistoryLogic.page_size(),
       history_week_only?: true
     )
     |> load_history()}
  end

  def handle_event("set_history_search", %{"search" => search}, socket) do
    {:noreply,
     socket
     |> assign(
       history_search: search,
       history_limit: HistoryLogic.page_size(),
       history_week_only?: true
     )
     |> load_history()}
  end

  # Widens the archive window: lifts the adaptive time box AND grows the
  # count limit by one page, so the click always reveals something
  # whether the window was time-cut or count-full. The whole window
  # re-reads — bounded, and it keeps one source of truth
  # (`history_limit`) instead of an accumulated cursor that PubSub
  # refreshes would have to merge.
  def handle_event("history_show_older", _params, socket) do
    {:noreply,
     socket
     |> assign(
       history_limit: socket.assigns.history_limit + HistoryLogic.page_size(),
       history_week_only?: false
     )
     |> load_history()}
  end

  # Pursuit detail modal — open / close via URL.

  def handle_event("select_pursuit", %{"id" => id}, socket) do
    {:noreply, push_patch(socket, to: build_pursuit_modal_path(socket, %{selected: id}))}
  end

  def handle_event("close_pursuit", _params, socket) do
    {:noreply, push_patch(socket, to: build_pursuit_modal_path(socket, %{selected: nil}))}
  end

  # Pursuit detail modal — manual actions. All four operate on
  # `selected_pursuit_id`; the open modal is the implicit target.

  # Dismiss takes a given-up download off the Failed group and closes its
  # window; History keeps it.
  def handle_event("dismiss_pursuit", _params, socket) do
    case Acquisition.dismiss_pursuit(socket.assigns.selected_pursuit_id) do
      {:ok, _pursuit} ->
        socket = socket |> load_pursuit_rows() |> build_view()
        {:noreply, push_patch(socket, to: build_pursuit_modal_path(socket, %{selected: nil}))}

      {:error, reason} ->
        Log.warning(:acquisition, "pursuit dismiss failed — #{inspect(reason)}")
        {:noreply, put_flash(socket, :error, Logic.failure_flash("dismiss the download", reason))}
    end
  end

  # Cancelling a pursuit has no undo: arm first, aimed at the open pursuit
  # so a modal opened on another one is never armed (MC0027 tier 2).
  def handle_event("cancel_pursuit", _params, socket) do
    case ArmGesture.press(socket, "cancel_pursuit", socket.assigns.selected_pursuit_id) do
      {:fire, socket} when socket.assigns.selected_pursuit_id != nil -> cancel_pursuit(socket)
      {_outcome, socket} -> {:noreply, socket}
    end
  end

  # Search again plans the given-up episodes under the person's planning
  # mode, as the Download button does; the plan skips every release they
  # already tried, so an empty board means nothing new has appeared.
  def handle_event("search_again", _params, socket) do
    mode = PlanningMode.value()

    case Plans.search_again(socket.assigns.selected_pursuit_id,
           approval_policy: PlanningMode.approval_policy(mode)
         ) do
      {:ok, plan} ->
        socket = socket |> assign(plan_drafts: load_drafts()) |> build_view()
        {:noreply, PlanFlow.land_plan(socket, mode, plan, plan.title, :leave)}

      {:error, reason} ->
        Log.warning(:acquisition, "search again failed — #{inspect(reason)}")
        {:noreply, put_flash(socket, :error, Logic.failure_flash("search again", reason))}
    end
  end

  def handle_event("request_decision", params, socket) do
    # An optional `unit-id` (unit-board swap) scopes the decision to one
    # unit of a composite — the alternatives list follows it because the
    # awaiting unit becomes the lead (Units.lead_of/1).
    args =
      case params do
        %{"unit-id" => unit_id} when is_binary(unit_id) ->
          %{pursuit_id: socket.assigns.selected_pursuit_id, unit_id: unit_id, prompt: @decision_prompt}

        _other ->
          %{pursuit_id: socket.assigns.selected_pursuit_id, prompt: @decision_prompt}
      end

    case RequestDecision.execute(args) do
      {:ok, _pursuit} ->
        {:noreply, socket |> put_flash(:info, "Pick a release below.") |> load_pursuit_detail()}

      {:error, reason} ->
        Log.warning(:acquisition, "request decision failed — #{inspect(reason)}")
        {:noreply, put_flash(socket, :error, Logic.failure_flash("switch to decision mode", reason))}
    end
  end

  def handle_event("withdraw_decision", _params, socket) do
    case Acquisition.withdraw_decision(socket.assigns.selected_pursuit_id) do
      {:ok, next} ->
        {:noreply, socket |> put_flash(:info, Logic.withdrawn_flash(next)) |> load_pursuit_detail()}

      {:error, reason} ->
        Log.warning(:acquisition, "withdraw decision failed — #{inspect(reason)}")
        {:noreply, put_flash(socket, :error, Logic.failure_flash("go on without a pick", reason))}
    end
  end

  # A pick is a write — the release recorded as a grabbing target, the grab
  # in its own job (campaign durable-work, G1) — so it runs here.
  #
  # The card's cached `SearchResult` is passed when present; otherwise the
  # guid, which `Acquisition.pick_alternative/3` reads back from the corpus
  # the card's search recorded it in.
  def handle_event(
        "pick_alternative",
        %{"pursuit-id" => pursuit_id, "guid" => guid, "label" => label},
        socket
      ) do
    arg =
      case get_in(socket.assigns, [:pursuit_detail, :decision_results_by_guid, guid]) do
        nil -> guid
        result -> result
      end

    case Acquisition.pick_alternative(pursuit_id, arg, label) do
      {:ok, _pursuit} ->
        {:noreply, load_pursuit_detail(socket)}

      {:error, reason} ->
        Log.warning(:acquisition, "pick alternative failed — #{inspect(reason)}")
        {:noreply, put_flash(socket, :error, Logic.failure_flash("pick that release", reason))}
    end
  end

  # Re-fetch decision-card alternatives. The Prowlarr round-trip can take
  # several seconds (especially with brace-expanded fan-out across
  # multiple indexers); doing it inline blocks the LiveView process
  # past the heartbeat window and the client disconnects.
  # We therefore:
  #
  #   1. event fires → flip the open card to `loading?: true` and render
  #      the spinner. Spawn a Task.Supervisor child to do the fetch.
  #   2. background task → resolve the new decision card, then
  #      `send(parent, {:alternatives_refreshed, pursuit_id, card})`.
  #   3. info handler matches that message → if the modal is still on
  #      the same pursuit, swap the card in and flash if Prowlarr
  #      returned nothing.
  def handle_event("refresh_alternatives", _params, socket) do
    case socket.assigns.pursuit_detail do
      %{decision_card: card} = detail when not is_nil(card) ->
        loading_card = %{card | loading?: true, alternatives: []}

        socket =
          assign(socket,
            pursuit_detail: %{detail | decision_card: loading_card, decision_results_by_guid: %{}}
          )

        pursuit_id = socket.assigns.selected_pursuit_id

        socket =
          start_async(socket, {:alternatives_refresh, pursuit_id}, fn ->
            case Pursuits.fetch(pursuit_id) do
              {:ok, pursuit} ->
                %{header: header, status: status} = Pursuits.detail_for(pursuit)

                # "Search Prowlarr again" is the user-initiated refresh —
                # it bypasses the corpus freshness gate (ADR-055).
                build_decision(pursuit, header.awaiting_decision?, status.search_queries, force: true)

              _ ->
                %{card: nil, results_by_guid: %{}}
            end
          end)

        {:noreply, socket}

      _ ->
        {:noreply, socket}
    end
  end

  # ---------------------------------------------------------------------------
  # Async work + queue polling
  # ---------------------------------------------------------------------------

  @impl true
  def handle_info(:capabilities_changed, socket) do
    prowlarr? = acquiring?(socket)

    socket =
      cond do
        prowlarr? and not socket.assigns.subscribed_acquisition? ->
          # Prowlarr just appeared mid-session: we never subscribed to
          # acquisition topics on mount — do it now, load the acquisition
          # state, and ping QueueMonitor so the queue populates without
          # waiting for the idle 30 s cadence.
          Acquisition.poll_queue_now()

          socket
          |> subscribe_acquisition_once()
          |> load_acquisition()
          |> assign(download_client_ready: Capabilities.download_client_ready?())

        prowlarr? ->
          # Some other capability changed (a TMDB test, the download client):
          # refresh the client flag and nudge the queue; the acquisition
          # state is already loaded.
          Acquisition.poll_queue_now()
          assign(socket, download_client_ready: Capabilities.download_client_ready?())

        true ->
          socket
      end

    {:noreply, build_view(socket)}
  end

  # A rung moved anywhere: the plan board's bookmark reads the ladder again.
  def handle_info({:search_session, session}, socket) do
    {:noreply, assign(socket, search_session: session)}
  end

  def handle_info({:run_grabs, picks}, socket) do
    query = socket.assigns.search_session.query

    # One composite pursuit for the whole batch (ADR-055) — pairs still
    # report per-pick outcomes for the grab message.
    pairs =
      case Acquisition.pick_targets(picks, query) do
        {:ok, pairs} -> pairs
        {:error, reason} -> Enum.map(picks, fn pick -> {pick, {:error, reason}} end)
      end

    Enum.each(pairs, fn
      {pick, {:error, reason}} ->
        Log.warning(:acquisition, "manual pick failed — #{pick.result.title} — #{inspect(reason)}")

      _ ->
        :ok
    end)

    ok_count = Enum.count(pairs, fn {_, outcome} -> match?({:ok, _}, outcome) end)
    err_count = length(pairs) - ok_count
    Log.info(:acquisition, "manual pick batch complete — #{ok_count} ok, #{err_count} failed")

    SearchSession.set_grab_message(Logic.build_grab_message(pairs))
    SearchSession.clear_results()
    SearchSession.set_grabbing(false)

    {:noreply, socket}
  end

  def handle_info({:queue_state, %MediaCentaur.Downloads.QueueState{} = state}, socket) do
    # Pass the items list through to the modal refresh so the modal's
    # download progress updates from the same snapshot the queue zone
    # is rendering — and without the DB reads a full `Pursuits.status_from/2`
    # rebuild would cost on every tick.
    # The client condition rides the same tick: the app's link is graded
    # in this very snapshot, and Prowlarr's link changes only as the
    # retry loop stamps targets, which a 10s cadence follows closely
    # enough.
    socket =
      socket
      |> assign_queue_from_state(state)
      |> assign(client_health: Acquisition.client_health())
      |> refresh_pursuit_status_if_open(state)

    {:noreply, socket}
  end

  # Terminal transitions also move pursuits from the active list into the
  # ledger — refresh both projections, then recompose.
  def handle_info(:reload_history, socket) do
    {:noreply, socket |> load_history() |> load_pursuit_rows() |> build_view()}
  end

  def handle_info(:refresh_storage, socket) do
    Process.send_after(self(), :refresh_storage, @storage_refresh_ms)
    {:noreply, start_async_storage(socket)}
  end

  # Prowlarr's availability moved: re-read the roster (free again once it
  # is up) and the sentence the board speaks.
  def handle_info({:integration_availability_changed, :prowlarr, _state}, socket) do
    {:noreply, socket |> assign(search_outage: SearchOutage.reason()) |> start_async_indexer_health()}
  end

  # A hand-off's availability is the Downloads tile's business — the
  # pursuit rows carry their own Waiting copy.
  def handle_info({:integration_availability_changed, _integration, _state}, socket),
    do: {:noreply, socket}

  # All `acquisition:updates` broadcasts are typed structs — either
  # `Pursuits.Events.*` (persisted timeline events) or `TargetEvents.*`
  # (transient lifecycle signals). TargetEvents trigger a History
  # reload (terminal state transitions show up there);
  # Pursuits.Events trigger a pursuit-row reload + modal sync.
  # The open board itself is `PlanHost`'s; the drafts list is this page's.
  def handle_info(%PlanEvents.Changed{}, socket),
    do: {:noreply, socket |> assign(plan_drafts: load_drafts()) |> build_view()}

  # The two event families are open sets (one struct per kind), so their
  # membership is a guard rather than one head per kind.
  def handle_info(%struct{}, socket) when TargetEvents.is_event(struct) do
    {:noreply, debounce(socket, :reload_timer, :reload_history, 500)}
  end

  def handle_info(%struct{} = event, socket) when PursuitEvents.is_event(struct) do
    socket =
      socket
      |> debounce(:pursuits_reload_timer, :reload_pursuits, 500)
      |> maybe_reload_modal_for_event(event)

    {:noreply, socket}
  end

  # Any other struct broadcast on a subscribed topic is not this page's.
  def handle_info(%_{}, socket), do: {:noreply, socket}

  def handle_info(:reload_pursuits, socket) do
    {:noreply, socket |> load_pursuit_rows() |> build_view()}
  end

  def handle_info(_msg, socket), do: {:noreply, socket}

  # Initial modal-open alternatives fetch. Drops the result if the user has
  # closed the modal or pivoted to another pursuit. No flash on empty — the
  # empty card's "Search Prowlarr again" CTA is self-explanatory.
  @impl true
  def handle_async({:pursuit_artwork, pursuit_id}, {:ok, urls}, socket) do
    case socket.assigns do
      %{selected_pursuit_id: ^pursuit_id, pursuit_detail: %{header: header} = detail}
      when not is_nil(header) ->
        updated = %{header | backdrop_url: urls.backdrop_url, logo_url: urls.logo_url}
        {:noreply, assign(socket, pursuit_detail: %{detail | header: updated})}

      _other ->
        {:noreply, socket}
    end
  end

  def handle_async({:pursuit_artwork, _pursuit_id}, {:exit, reason}, socket) do
    Log.warning(:acquisition, "artwork fetch crashed — #{inspect(reason)}")
    {:noreply, socket}
  end

  def handle_async({:alternatives_fetch, pursuit_id}, {:ok, decision}, socket) do
    socket = clear_alternatives_fetch(socket, pursuit_id)

    case socket.assigns do
      %{selected_pursuit_id: ^pursuit_id, pursuit_detail: %{} = detail} ->
        {:noreply,
         assign(socket,
           pursuit_detail: %{
             detail
             | decision_card: decision.card,
               decision_results_by_guid: decision.results_by_guid
           }
         )}

      _ ->
        {:noreply, socket}
    end
  end

  # A crashed fetch releases the mark too, or the modal would never
  # search that pursuit again for the life of the LiveView.
  def handle_async({:alternatives_fetch, pursuit_id}, {:exit, reason}, socket) do
    Log.warning(:acquisition, "alternatives fetch for #{pursuit_id} failed — #{inspect(reason)}")
    {:noreply, clear_alternatives_fetch(socket, pursuit_id)}
  end

  # "Search Prowlarr again" refresh. Same stale-guard; flashes on empty.
  def handle_async({:alternatives_refresh, pursuit_id}, {:ok, decision}, socket) do
    case socket.assigns do
      %{selected_pursuit_id: ^pursuit_id, pursuit_detail: %{} = detail} ->
        socket =
          assign(socket,
            pursuit_detail: %{
              detail
              | decision_card: decision.card,
                decision_results_by_guid: decision.results_by_guid
            }
          )

        socket =
          case decision.card do
            %{alternatives: []} ->
              put_flash(socket, :info, "Prowlarr returned no new alternatives.")

            _ ->
              socket
          end

        {:noreply, socket}

      _ ->
        {:noreply, socket}
    end
  end

  def handle_async(:acquisition_storage, {:ok, drives}, socket) do
    {:noreply, assign(socket, storage_drives: drives)}
  end

  def handle_async(:indexer_health, {:ok, health}, socket) do
    {:noreply, assign(socket, search_health: health, search_outage: SearchOutage.reason())}
  end

  def handle_async(name, {:exit, reason}, socket) do
    Log.warning(:acquisition, "acquisition async #{inspect(name)} failed — #{inspect(reason)}")
    {:noreply, socket}
  end

  # ---------------------------------------------------------------------------
  # Pursuit detail modal — loading + refresh helpers (moved from the
  # legacy PursuitLive when the detail page collapsed into a modal).
  # ---------------------------------------------------------------------------

  # Full load — includes the (possibly Prowlarr-hitting) decision card
  # build. Used on initial open and on pursuit-lifecycle events.
  # A TMDB pursuit whose local artwork lookup came back empty fetches
  # and caches it off-process (one TMDB detail call + the standard
  # ImageStore downloads); the result re-lands on the open header only.
  defp cancel_download(socket, id, title) do
    case Acquisition.cancel_download(id) do
      :ok ->
        Log.info(:acquisition, "cancelled download — #{title}")
        # Optimistically drop the row so the user sees feedback now,
        # AND remember the id so the next snapshot — which may still
        # contain the row if qBittorrent's DELETE hasn't propagated —
        # can't ghost it back. Logic.apply_pending_cancels/3 expires
        # the entry after a short grace window so a failed cancel
        # eventually surfaces.
        remaining = Enum.reject(socket.assigns.active_queue, &(&1.id == id))

        pending_cancels =
          Map.put(
            socket.assigns.pending_cancels,
            id,
            System.monotonic_time(:second)
          )

        # Hurry the next reconciliation along instead of waiting for
        # QueueMonitor's idle cadence.
        Acquisition.poll_queue_now()

        socket
        |> assign(active_queue: remaining, pending_cancels: pending_cancels)
        |> put_flash(:info, "Cancelled “#{title}”.")

      {:error, reason} ->
        Log.warning(:acquisition, "cancel failed — #{title} — #{inspect(reason)}")
        put_flash(socket, :error, Logic.failure_flash("cancel “#{title}”", reason))
    end
  end

  defp cancel_pursuit(socket) do
    case Acquisition.cancel_pursuit(socket.assigns.selected_pursuit_id) do
      {:ok, _pursuit} ->
        {:noreply, socket |> put_flash(:info, "Download cancelled.") |> load_pursuit_detail()}

      {:error, reason} ->
        Log.warning(:acquisition, "pursuit cancel failed — #{inspect(reason)}")
        {:noreply, put_flash(socket, :error, Logic.failure_flash("cancel the download", reason))}
    end
  end

  defp maybe_fetch_artwork(socket, header) do
    recipe = header.recipe

    if recipe.type == :tmdb and recipe.tmdb_id != nil and is_nil(header.backdrop_url) and
         Capabilities.tmdb_ready?() do
      pursuit_id = header.id

      start_async(socket, {:pursuit_artwork, pursuit_id}, fn ->
        MediaCentaur.TmdbArtwork.ensure(recipe.tmdb_type, recipe.tmdb_id)
      end)
    else
      socket
    end
  end

  defp load_pursuit_detail(%{assigns: %{selected_pursuit_id: nil}} = socket) do
    assign(socket, pursuit_detail: nil)
  end

  defp load_pursuit_detail(%{assigns: %{selected_pursuit_id: id}} = socket) do
    case Pursuits.fetch(id) do
      {:ok, %Pursuit{} = pursuit} ->
        # One DB read for the pursuit; the header and status assemblers
        # reuse the struct. DB-only work below; the
        # Prowlarr decision-card fetch is dispatched off-process so the
        # modal opens in <5 ms regardless of indexer latency
        # (ADR-044).
        %{header: header, status: status, timeline: timeline, unit_board: unit_board} =
          Pursuits.detail_for(pursuit)

        socket = maybe_fetch_artwork(socket, header)

        {card, results_by_guid, needs_fetch?} =
          decision_card_or_placeholder(
            pursuit,
            header.awaiting_decision?,
            status.search_queries,
            socket.assigns.pursuit_detail
          )

        socket =
          assign(socket,
            pursuit_detail: %{
              header: header,
              status: status,
              timeline: timeline,
              unit_board: unit_board,
              decision_card: card,
              withdrawal: card && Pursuits.withdrawal(pursuit),
              decision_results_by_guid: results_by_guid,
              not_found?: false
            }
          )

        if needs_fetch?, do: start_async_alternatives_fetch(socket, pursuit.id), else: socket

      {:error, :not_found} ->
        assign(socket,
          pursuit_detail: %{
            header: nil,
            status: nil,
            timeline: nil,
            unit_board: nil,
            decision_card: nil,
            withdrawal: nil,
            decision_results_by_guid: %{},
            not_found?: true
          }
        )
    end
  end

  # Three-tuple decision for the modal-open path:
  #
  #   * `{cached_card, cached_results, false}` — pursuit is awaiting
  #     decision and we already have alternatives for it in socket
  #     state (a PubSub-driven `maybe_reload_modal_for_event/2` reload
  #     while the modal is open). Reuse them to avoid a redundant
  #     Prowlarr round-trip on every event burst.
  #   * `{loading_card, %{}, true}` — pursuit is awaiting decision and
  #     this is a first open (or the user pivoted to a different
  #     pursuit). Render the card immediately in its `loading?: true`
  #     state and dispatch the Prowlarr fetch as a Task; the result
  #     lands on the `{:alternatives_loaded, _, _}` handle_info clause
  #     below.
  #   * `{nil, %{}, false}` — pursuit is not awaiting decision; no card.
  defp decision_card_or_placeholder(%Pursuit{} = pursuit, true = _awaiting?, queries, cached) do
    case cached do
      %{
        decision_card: %ViewModels.DecisionCard{pursuit_id: id, loading?: false} = vm,
        decision_results_by_guid: results
      }
      when id == pursuit.id ->
        {vm, results, false}

      _ ->
        loading = %ViewModels.DecisionCard{
          pursuit_id: pursuit.id,
          prompt: decision_prompt(pursuit),
          alternatives: [],
          loading?: true,
          search_queries: queries
        }

        {loading, %{}, true}
    end
  end

  defp decision_card_or_placeholder(_pursuit, _awaiting?, _queries, _cached), do: {nil, %{}, false}

  # The worker that asked for the decision said why ("Only a pack has
  # this episode…"); the card repeats its words. The generic prompt is
  # for decisions the user opened themselves.
  defp decision_prompt(%Pursuit{} = pursuit),
    do: Pursuits.latest_decision_prompt(pursuit.id) || @decision_prompt

  # Owned async (ADR-049): runs off the LV process via start_async/3 so the
  # WebSocket handler returns immediately, the task is cancelled with the
  # LiveView, and tests can await it. Result lands in
  # `handle_async({:alternatives_fetch, pursuit_id}, …)`, which ignores it
  # if the user has closed the modal or selected a different pursuit.
  #
  # One fetch per pursuit at a time. `load_pursuit_detail/1` runs on every
  # pursuit lifecycle event while the modal is open, and until the first
  # fetch lands there is no cached card, so each event looked like a first
  # open and asked for another search set. LiveView does NOT cancel a task
  # when `start_async/3` is called with a name already in flight — it
  # overwrites the tracking entry (`Phoenix.LiveView.Async.run_async_task/5`)
  # and drops the older task's result, but the task itself runs to
  # completion. Both sets hit Prowlarr; only the later one is rendered.
  # Prowlarr searches are metered, so the duplicate is real cost.
  #
  # `alternatives_fetches_in_flight` is the mark, keyed by pursuit id so
  # pivoting to another pursuit is never blocked by the previous one's
  # fetch. It is cleared in `handle_async/3` on both the `{:ok, _}` and
  # `{:exit, _}` landings. The user-initiated "Search Prowlarr again"
  # (`{:alternatives_refresh, _}`) is a different async name and is
  # deliberately not gated — it bypasses the corpus by design.
  defp start_async_alternatives_fetch(socket, pursuit_id) do
    if MapSet.member?(socket.assigns.alternatives_fetches_in_flight, pursuit_id) do
      socket
    else
      socket
      |> assign(
        :alternatives_fetches_in_flight,
        MapSet.put(socket.assigns.alternatives_fetches_in_flight, pursuit_id)
      )
      |> start_async({:alternatives_fetch, pursuit_id}, fn ->
        case Pursuits.fetch(pursuit_id) do
          {:ok, pursuit} ->
            %{header: header, status: status} = Pursuits.detail_for(pursuit)
            build_decision(pursuit, header.awaiting_decision?, status.search_queries)

          _ ->
            %{card: nil, results_by_guid: %{}}
        end
      end)
    end
  end

  defp clear_alternatives_fetch(socket, pursuit_id) do
    assign(
      socket,
      :alternatives_fetches_in_flight,
      MapSet.delete(socket.assigns.alternatives_fetches_in_flight, pursuit_id)
    )
  end

  # Cheap refresh — re-derives only the queue-dependent fields against
  # the queue snapshot we just received, with no DB round-trip. Lifecycle
  # events still trigger a full `load_pursuit_detail/1` via the
  # `pursuit-event` debounce handler. See audit C1.
  defp refresh_pursuit_status_if_open(socket, %MediaCentaur.Downloads.QueueState{} = queue_state) do
    case socket.assigns do
      %{selected_pursuit_id: nil} ->
        socket

      %{pursuit_detail: %{status: %_{} = status} = detail} ->
        refreshed = Pursuits.refresh_status_download(status, queue_state)
        assign(socket, pursuit_detail: %{detail | status: refreshed})

      _ ->
        socket
    end
  end

  defp maybe_reload_modal_for_event(socket, %{pursuit_id: pursuit_id}) do
    if socket.assigns.selected_pursuit_id == pursuit_id do
      load_pursuit_detail(socket)
    else
      socket
    end
  end

  defp maybe_reload_modal_for_event(socket, _event), do: socket

  # Draft rows carry their identity artwork when release tracking's local
  # cache has it (`TmdbArtwork.urls/2` — DB + disk only, no network); the
  # synthetic hue gradient stays the fallback.
  defp load_drafts do
    drafts = Plans.list_drafts()
    found_counts = Plans.found_unit_counts(Enum.map(drafts, & &1.id))

    Enum.map(drafts, fn plan ->
      %{
        id: plan.id,
        title: plan.title,
        status: plan.status,
        # The board's own emptiness (`PlanBoard.empty?/1`): ready with no
        # release found. The card's subline must not promise an Approve
        # the modal will not offer.
        empty?: plan.status == "ready" and not Map.has_key?(found_counts, plan.id),
        backdrop_url: MediaCentaur.TmdbArtwork.urls(plan.tmdb_type, plan.tmdb_id).backdrop_url
      }
    end)
  end

  # Builds the decision card for a pursuit awaiting a decision. Prowlarr
  # load is capped by the corpus freshness gate inside
  # `Acquisition.list_alternatives_for/2` (ADR-055), not here.
  #
  # Returns both the display VM (`card`) and the raw `[SearchResult.t()]`
  # keyed by guid (`results_by_guid`). The LV stores both so
  # `handle_event("pick_alternative", ...)` can pass the cached struct
  # straight to `Acquisition.pick_alternative/3`, skipping the otherwise
  # mandatory Prowlarr round-trip to look the result up by guid.
  defp build_decision(pursuit, awaiting?, search_queries, search_opts \\ [])

  defp build_decision(%Pursuit{} = pursuit, true = _awaiting?, search_queries, search_opts) do
    %{offered: offered, left_out: left_out} = Acquisition.assess_alternatives_for(pursuit, search_opts)

    card = %ViewModels.DecisionCard{
      pursuit_id: pursuit.id,
      prompt: decision_prompt(pursuit),
      alternatives:
        Enum.map(offered, fn {result, assessment} -> Alternative.from(result, assessment) end),
      loading?: false,
      left_out: ViewModels.Rejection.summary(left_out),
      search_queries: search_queries
    }

    %{
      card: card,
      results_by_guid: Map.new(offered, fn {result, _assessment} -> {result.guid, result} end)
    }
  end

  defp build_decision(_pursuit, _awaiting?, _search_queries, _search_opts),
    do: %{card: nil, results_by_guid: %{}}

  defp load_history(socket) do
    {rows, has_older?} =
      compute_history_rows(
        socket.assigns.history_filter,
        socket.assigns.history_search,
        socket.assigns.history_limit,
        socket.assigns.history_week_only?,
        socket.assigns.today
      )

    assign(socket,
      history_rows: rows,
      history_has_older?: has_older?,
      loaded_history_params: {socket.assigns.history_filter, socket.assigns.history_search}
    )
  end

  defp retry_terms(socket, []), do: socket.assigns.search_session

  defp retry_terms(_socket, terms), do: SearchSession.retry_search_terms(terms)

  # ---------------------------------------------------------------------------
  # Grouped-compact-rows renderer — pattern-matches on the
  # `Logic.group_pursuit_rows/2` output. Lives on the parent so both
  # zones (Active Pursuits and History) share one render helper. Each
  # zone produces its own grouped list; the renderer doesn't know which
  # zone called it.
  # ---------------------------------------------------------------------------

  attr :entries, :list,
    required: true,
    doc:
      "Output of `Logic.group_pursuit_rows/2` — a mixed list of `{:single, PursuitRow.t()}` and `{:group, %{title, state, count, verb, severity, expanded?, vms}}` tagged tuples. Heterogeneous by design (the grouping helper interleaves singles and groups in input order); `:list` is the tightest type the component can declare."

  defp grouped_compact_rows(assigns) do
    ~H"""
    <%= for entry <- @entries do %>
      <%= case entry do %>
        <% {:single, vm} -> %>
          <PursuitRow.pursuit_row vm={vm} density={:compact} />
        <% {:group, data} -> %>
          <PursuitGroup.pursuit_group
            title={data.title}
            state={data.state}
            awaiting?={data.awaiting?}
            count={data.count}
            verb={data.verb}
            severity={data.severity}
            vms={data.vms}
            id={data.id}
            expanded?={data.expanded?}
          />
      <% end %>
    <% end %>
    """
  end

  # Approval submits real grabs (Prowlarr → indexer → download client) —
  # seconds of network per release. Running it inline froze the LV, so it
  # rides an owned async (ADR-049) behind an "Approving…" button state.
end
