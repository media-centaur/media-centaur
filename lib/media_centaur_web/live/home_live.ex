defmodule MediaCentaurWeb.HomeLive do
  @moduledoc """
  Cinematic landing page — the app's root route (`/`).

  Composes data from Library, ReleaseTracking, and WatchHistory contexts:
  hero card + Continue Watching + Coming Up + Recently Added. Pure
  assembly lives in `MediaCentaurWeb.HomeLive.Logic` per ADR-030.
  """
  use MediaCentaurWeb, :live_view
  use MediaCentaurWeb.Live.TitleDetailHost
  use MediaCentaurWeb.Live.PlanHost
  use MediaCentaurWeb.Live.SpoilerFreeAware
  use MediaCentaurWeb.Live.CardPlayButtonAware
  use MediaCentaurWeb.Live.LetterboxdLinksAware

  alias MediaCentaur.{
    Acquisition,
    Capabilities,
    Library.Views,
    ReleaseTracking,
    WatchHistory
  }

  alias MediaCentaur.ReleaseTracking.Views, as: ReleaseTrackingViews

  alias MediaCentaurWeb.Components.{
    ContinueWatchingRow,
    DetailPanel,
    HeroBackdrop,
    HeroCard,
    Marquee,
    PosterRow,
    ShelfHead
  }

  alias MediaCentaurWeb.Live.ReviewModal
  alias MediaCentaurWeb.Live.Subscriptions
  alias MediaCentaurWeb.Live.TitleDetailHost
  alias MediaCentaurWeb.Live.PlanHost
  alias MediaCentaurWeb.HomeLive.Logic

  @impl true
  def mount(_params, _session, socket) do
    socket = assign(socket, page_title: "Home")

    # Declared through the one door: the title detail host declares the
    # modal's topics; this page the projections (ADR-041 — the source
    # topics are observed by the projections themselves; the page reacts
    # to `:library_view_updated` and `:release_tracking_view_updated`),
    # watch history, and the pipeline's stats (the "Importing your
    # media" empty-state reason). Availability reaches this page only as
    # the `:library_view_updated` each projection broadcasts after
    # re-resolving its rows (`Library.Views.ItemAvailability`).
    socket =
      Enum.reduce(
        [WatchHistory, Views, ReleaseTrackingViews, MediaCentaur.Pipeline.Stats],
        socket,
        &Subscriptions.subscribe(&2, &1)
      )

    socket =
      socket
      |> assign(:loaded?, false)
      |> assign(:today, Date.utc_today())
      |> assign(:continue_timer, nil)
      |> assign(:coming_up_timer, nil)
      |> assign(:recently_added_timer, nil)
      |> assign(:hero_timer, nil)
      |> assign(:media_dirs, MediaCentaur.Settings.Config.get(:media_dirs) || [])
      |> assign(:media_dirs_configured?, media_dirs_configured?())
      |> assign(:pipeline_queue_depth, 0)
      |> assign(:scanning, false)
      |> assign_empty_sections()

    {:ok, socket}
  end

  defp assign_empty_sections(socket) do
    socket
    |> assign(:hero, nil)
    |> assign(:continue_items, [])
    |> assign(:coming_up, [])
    |> assign(:recently_added, [])
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app
      profile={@profile}
      profiles={@profiles}
      viewing_layer={assigns[:viewing_layer]}
      features={@features}
      flash={@flash}
      current_path="/"
      full_width
      badges={assigns[:badges] || %MediaCentaurWeb.ShellBadges.Counts{}}
    >
      <%!-- Home page positioning context. `relative` makes this the anchor
            for the absolutely positioned atmosphere layers, and because it
            sizes naturally to its content (unlike Layouts.app's flex-1 inner
            div) the side-dim's `bottom` reaches the true page bottom.

            Input system: the home page is a vertical stack of horizontal
            SHELF zones (hero + content rows). `data-nav-default-zone="home"`
            selects the `home` nav-graph layout. There is deliberately no page
            behavior — everything the page once needed one for (pinning the
            hero to the page top) is now declared on the hero itself with
            `data-nav-reveal`. See the `input-system` skill. --%>
      <div
        class="relative"
        data-nav-default-zone="home"
        data-nav-transient-params="title,entity,view,activity,plan"
      >
        <%!-- ── Page atmosphere (z-index 0) ──
              Backdrop image fades into base-100 at the top of the page. The
              side-dim continues the hero's left-anchored darkening down the
              entire page height so row titles sit on the same calm band.
              Both escape main's `px-6 py-6` padding and scroll with the page. --%>
        <div :if={@hero && @hero.backdrop_url} class="page-backdrop" aria-hidden="true">
          <HeroBackdrop.hero_backdrop backdrop_url={@hero.backdrop_url} />
        </div>
        <div :if={@hero} class="page-side-dim" aria-hidden="true"></div>

        <%!-- ── Hero (z-index 1) ──
              Breaks out of main's padding to fill available width. The hero
              keeps a plain `.row-scroll.row-scroll-hero` track for the shelf
              scroll system's styling (edge to edge, no fade, no reserve); one
              full-bleed item has nothing to scroll, so it is deliberately not
              a `ScrollRow`.

              `data-nav-reveal` makes the whole hero the thing scrolled into
              view when its Play / More info buttons take focus. The CTAs sit
              low in a full-bleed backdrop, so revealing a button on its own
              parks it at the bottom of the viewport with the title and artwork
              stranded above. --%>
        <div
          :if={@hero}
          class="relative z-[1] -mx-6 -mt-6"
          data-nav-zone="hero"
          data-nav-reveal
        >
          <div class="row-scroll row-scroll-hero">
            <div class="w-full" data-row-item>
              <HeroCard.hero_card item={@hero}>
                <:actions>
                  <%!-- Play starts playback in place (UIDR-027) — no modal;
                        More info is the modal's front door. The shared entity
                        id lets modal-close focus restoration target the hero
                        shelf. --%>
                  <.button
                    variant="primary"
                    size="lg"
                    phx-click="play"
                    phx-value-id={@hero.entity_id}
                    data-nav-item
                    data-entity-id={@hero.entity_id}
                    tabindex="0"
                  >
                    <.icon name="hero-play-mini" class="size-5" /> Play
                  </.button>
                  <.button
                    variant="secondary"
                    size="lg"
                    class="text-white"
                    phx-click="select_entity"
                    phx-value-id={@hero.entity_id}
                    data-nav-item
                    data-entity-id={@hero.entity_id}
                    tabindex="0"
                  >
                    <.icon name="hero-information-circle-mini" class="size-5" /> More info
                  </.button>
                </:actions>
              </HeroCard.hero_card>
            </div>
          </div>
        </div>

        <%!-- ── Content rows (z-index 2) ──
              Each shelf's section is its vertical reveal subject
              (`data-nav-reveal`), so a reveal shows the heading with the row
              and every tile shares one resting position — the marquee's tiles
              differ in height, and framing each one moved the page between
              them. Sideways, the row still scrolls to the focused card. `end`
              gives one resting position whichever way the cursor arrived.
              Every shelf but the last declares `data-nav-reveal-next`:
              descending to it also shows the shelf below, measured where that
              shelf actually is. --%>
        <div class={[
          "relative z-[2] space-y-10",
          @hero && "-mt-8"
        ]}>
          <section
            :if={@continue_items != []}
            data-row="continue-watching"
            data-nav-zone="continue"
            data-nav-reveal
            data-nav-reveal-block="end"
            data-nav-reveal-next
          >
            <ShelfHead.shelf_head title="Continue Watching" see_all_href="/library?sort=watched" />
            <ContinueWatchingRow.continue_watching_row
              items={@continue_items}
              show_play_button={@show_play_button}
            />
          </section>

          <section
            :if={@recently_added != []}
            data-row="recently-added"
            data-nav-zone="recently"
            data-nav-reveal
            data-nav-reveal-block="end"
            data-nav-reveal-next
          >
            <ShelfHead.shelf_head title="Recently Added" see_all_href="/library" />
            <PosterRow.poster_row
              id="recently-added-row"
              items={@recently_added}
              see_all_href="/library"
              show_play_button={@show_play_button}
            />
          </section>

          <section
            :if={@coming_up != []}
            data-row="coming-up"
            data-nav-zone="coming_up"
            data-nav-reveal
            data-nav-reveal-block="end"
          >
            <ShelfHead.shelf_head title="Coming Up" see_all_href="/watchlist" />
            <Marquee.marquee id="coming-up-marquee" items={@coming_up} see_all_href="/watchlist" />
          </section>

          <%!-- Empty state if everything is empty --%>
          <.home_empty_state
            :if={
              @hero == nil and @continue_items == [] and @coming_up == [] and
                @recently_added == []
            }
            media_dirs_configured?={@media_dirs_configured?}
            tmdb_ready?={@tmdb_ready}
            pipeline_queue_depth={@pipeline_queue_depth}
            scanning={@scanning}
          />
        </div>

        <%!-- Detail modal (always in DOM for smooth backdrop-filter) --%>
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
          letterboxd_links={@letterboxd_links}
          tmdb_ready={@tmdb_ready}
          finished_id={@finished_id}
        />
        <PlanHost.overlay plan={@plan} disclosures={@disclosures} armed_gesture={@armed_gesture} />
      </div>
    </Layouts.app>
    """
  end

  @impl true
  def handle_params(%{"zone" => zone} = params, _uri, socket) do
    forward_params = Map.delete(params, "zone")
    query = if forward_params == %{}, do: "", else: "?" <> URI.encode_query(forward_params)

    destination =
      case zone do
        "library" -> "/library"
        _ -> nil
      end

    if destination do
      {:noreply, push_navigate(socket, to: destination <> query)}
    else
      {:noreply, ensure_loaded(socket)}
    end
  end

  def handle_params(_params, _uri, socket), do: {:noreply, ensure_loaded(socket)}

  # First-render data load — runs on BOTH the disconnected (static) and
  # connected renders so the first paint already carries real sections, not
  # the empty-state placeholder. Desktop first-paint correctness (see
  # AGENTS.md → LiveView callbacks): the load is local (ETS views + a
  # playback-session read), so there is no traffic-scaling reason to defer
  # it behind `connected?`. Do not re-add that gate — it reintroduces the
  # empty-state flash.
  defp ensure_loaded(socket) do
    if socket.assigns.loaded? do
      socket
    else
      socket
      |> assign_all()
      |> assign(:loaded?, true)
    end
  end

  # --- TitleDetailHost ---

  # This page holds no snapshot of its own: every title it opens is one
  # the library owns, and the host reads it by identity.
  @impl TitleDetailHost
  def page_facts(_socket, _ref, _params), do: {nil, %{}}

  @impl TitleDetailHost
  def overlay_path(_socket, []), do: ~p"/"
  def overlay_path(_socket, query), do: ~p"/?#{query}"

  @impl TitleDetailHost
  def download_started(socket), do: TitleDetailHost.close_title(socket)

  @impl true
  def handle_info(:reload_hero, socket) do
    {:noreply, assign_hero(socket)}
  end

  def handle_info(:reload_continue_watching, socket) do
    {:noreply, socket |> assign_continue_watching() |> assign_hero()}
  end

  def handle_info(:reload_coming_up, socket) do
    {:noreply, assign_coming_up(socket, Date.utc_today())}
  end

  def handle_info(:reload_recently_added, socket) do
    {:noreply, assign_recently_added(socket)}
  end

  # Modal-state messages (`:entities_changed`, `:playback_state_changed`,
  # `:entity_progress_updated`, `:extra_progress_updated`) are handled by
  # the title detail host's `:handle_info` hook before they land here.
  # Host-level work (section reloads) happens via the catch-all below.

  def handle_info({:playback_failed, %{payload: payload}}, socket) do
    {:noreply,
     put_flash(
       socket,
       :error,
       MediaCentaurWeb.LibraryFormatters.playback_failed_flash(payload)
     )}
  end

  # The empty state distinguishes "importing" from "nothing imported", so it
  # needs the queue depth the same way Library's does.
  def handle_info({:pipeline_stats_updated, :content}, socket) do
    snapshot = MediaCentaur.Pipeline.Stats.get_snapshot()
    depth = snapshot.discovery_queue_depth + snapshot.import_queue_depth
    {:noreply, assign(socket, pipeline_queue_depth: depth)}
  end

  def handle_info({:pipeline_stats_updated, :image}, socket), do: {:noreply, socket}

  def handle_info({:config_updated, :media_dirs, _entries}, socket) do
    {:noreply, assign(socket, media_dirs_configured?: media_dirs_configured?())}
  end

  def handle_info(message, socket), do: schedule_section_reloads(socket, message)

  # Owned async (ADR-049, MC0019). Home is where a new user lands, so the
  # `:nothing_imported` reason offers the scan in place rather than sending
  # them to another page to find the same button.
  @impl true
  def handle_event("scan", _params, socket) do
    {:noreply,
     socket
     |> assign(scanning: true)
     |> start_async(:scan, fn -> MediaCentaur.Watcher.Rescan.scan() end)}
  end

  @impl true
  def handle_async(:scan, {:ok, {:ok, _count}}, socket) do
    {:noreply, assign(socket, scanning: false)}
  end

  def handle_async(:scan, {:ok, {:error, _reason}}, socket) do
    {:noreply, assign(socket, scanning: false)}
  end

  # A crash reaches here, so the "Scanning…" label always clears.
  def handle_async(:scan, {:exit, _reason}, socket) do
    {:noreply, assign(socket, scanning: false)}
  end

  defp schedule_section_reloads(socket, message) do
    socket =
      message
      |> Logic.section_reloaders()
      |> Enum.reduce(socket, &schedule_section_reload/2)

    {:noreply, socket}
  end

  defp schedule_section_reload(:hero, socket), do: debounce(socket, :hero_timer, :reload_hero, 500)

  defp schedule_section_reload(:continue_watching, socket),
    do: debounce(socket, :continue_timer, :reload_continue_watching, 500)

  defp schedule_section_reload(:coming_up, socket),
    do: debounce(socket, :coming_up_timer, :reload_coming_up, 500)

  defp schedule_section_reload(:recently_added, socket),
    do: debounce(socket, :recently_added_timer, :reload_recently_added, 500)

  defp assign_all(socket) do
    today = Date.utc_today()

    socket
    |> assign_continue_watching()
    |> assign_hero()
    |> assign_coming_up(today)
    |> assign_recently_added()
  end

  defp assign_hero(socket) do
    # Reads `continue_items`: the hero is never one of the row's first titles.
    hero = Logic.select_hero(load_hero_candidates(), socket.assigns.continue_items)
    assign(socket, :hero, Logic.hero_card_item(hero))
  end

  defp assign_continue_watching(socket) do
    assign(
      socket,
      :continue_items,
      Logic.continue_watching_items(load_progress(socket), socket.assigns.title_playback)
    )
  end

  defp assign_coming_up(socket, today) do
    items =
      today
      |> load_coming_up()
      |> Logic.coming_up_picks()
      |> with_grab_statuses()
      |> Logic.coming_up_items(today)

    assign(socket, :coming_up, items)
  end

  defp assign_recently_added(socket) do
    assign(
      socket,
      :recently_added,
      Logic.recently_added_items(load_recently_added())
    )
  end

  # --- Data loaders ---
  # Each loader returns a list of plain maps in the shape Logic expects.
  # Loaders returning [] are intentional stubs — see WIRE(4.6) comments.

  defp load_progress(socket), do: Views.continue_watching(socket.assigns.profile.id, limit: 24)

  # Every tracked release in the next 90 days; Logic picks the shows.
  defp load_coming_up(today), do: ReleaseTrackingViews.coming_up(today, Date.add(today, 90))

  # The grab status of each pick's release — looked up for the shown
  # releases only, since the lookup is one SQL clause per key.
  defp with_grab_statuses(picks) do
    grab_statuses =
      if Capabilities.prowlarr_ready?() do
        picks |> Enum.map(&release_grab_key(&1.release)) |> Acquisition.statuses_for_releases()
      else
        %{}
      end

    Enum.map(picks, fn %{release: release} = pick ->
      status =
        case Map.get(grab_statuses, release_grab_key(release)) do
          nil -> :scheduled
          {_pursuit, nil} -> :seeking
          {_pursuit, target} -> target_status_atom(target.status)
        end

      %{pick | release: %{release | status: status}}
    end)
  end

  defp release_grab_key(release) do
    {to_string(release.item.tmdb_id), ReleaseTracking.tmdb_type_for(release.item.media_type),
     release.season_number, release.episode_number}
  end

  defp target_status_atom("acquired"), do: :acquired
  defp target_status_atom("succeeded"), do: :acquired
  defp target_status_atom("seeking"), do: :seeking
  defp target_status_atom("grabbing"), do: :grabbing
  defp target_status_atom(_), do: :scheduled

  defp load_recently_added, do: Views.recently_added(limit: 30)

  defp load_hero_candidates, do: Views.hero_candidates()

  attr :media_dirs_configured?, :boolean, required: true
  attr :tmdb_ready?, :boolean, required: true
  attr :pipeline_queue_depth, :integer, required: true
  attr :scanning, :boolean, required: true

  # Home is empty for one of four reasons and each takes a different action.
  # `LibraryHelpers.empty_library_reason/1` decides which; the page never asserts a cause it has
  # not diagnosed (it used to claim "no media directory has been scanned"
  # unconditionally, which is wrong the moment one is configured).
  defp home_empty_state(assigns) do
    assigns =
      assign(
        assigns,
        :reason,
        MediaCentaurWeb.LibraryHelpers.empty_library_reason(%{
          media_dirs_configured?: assigns.media_dirs_configured?,
          tmdb_ready?: assigns.tmdb_ready?,
          pipeline_queue_depth: assigns.pipeline_queue_depth
        })
      )

    ~H"""
    <.empty_state
      :if={@reason == :no_media_dirs}
      icon="hero-film"
      headline="Point it at your media"
      data-nav-zone="hero"
    >
      Home fills itself once files are found: a hero for what to watch next, the titles you are
      partway through, new episodes on the way and what was added last.
      <:action>
        <.button
          variant="primary"
          size="sm"
          navigate={~p"/settings?section=library"}
          data-nav-item
          tabindex="0"
        >
          Add a media directory
        </.button>
      </:action>
      <:action>
        <.button variant="dismiss" size="sm" navigate={~p"/guide"} data-nav-item tabindex="0">
          Read the guide
        </.button>
      </:action>
    </.empty_state>

    <.empty_state
      :if={@reason == :tmdb_not_ready}
      icon="hero-key"
      headline="Connect TMDB to import your media"
      data-nav-zone="hero"
    >
      Files are identified with The Movie Database before they join your library. The files in
      your media directories are imported once a TMDB key is saved and its test passes.
      <:action>
        <.button
          variant="primary"
          size="sm"
          navigate={~p"/settings?section=tmdb"}
          data-nav-item
          tabindex="0"
        >
          Open TMDB settings
        </.button>
      </:action>
    </.empty_state>

    <.empty_state
      :if={@reason == :importing}
      icon="hero-arrow-down-on-square-stack"
      headline="Importing your media"
      data-nav-zone="hero"
    >
      {@pipeline_queue_depth} file{if @pipeline_queue_depth == 1, do: "", else: "s"} to go. Titles
      appear here as they are identified.
    </.empty_state>

    <.empty_state
      :if={@reason == :nothing_imported}
      icon="hero-film"
      headline="Nothing imported yet"
      data-nav-zone="hero"
    >
      Your media directories are set, but no video files have been imported from them.
      <:action>
        <.button
          variant="primary"
          size="sm"
          phx-click="scan"
          disabled={@scanning}
          data-nav-item
          tabindex="0"
        >
          {if @scanning, do: "Scanning…", else: "Scan media directories"}
        </.button>
      </:action>
    </.empty_state>
    """
  end
end
