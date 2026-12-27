defmodule MediaCentaurWeb.Components.Detail.SeasonList do
  @moduledoc """
  The TV-series content list of the detail modal: the season accordion
  with its dense episode rows, gap/upcoming placeholders, per-season
  extras, and the list-level "Show details" toggle.

  Renders exclusively from the typed
  `[%MediaCentaurWeb.ViewModel.SeasonView{}]` list composed by
  `MediaCentaurWeb.ViewModel.SeriesDetail` — each `SeasonView` carries
  tagged `EpisodeRow.{Library, Missing, Upcoming}` items the
  renderer pattern-matches on. No tuple ADTs, no shape-guessing.

  Row chrome (watched toggle, progress underline, state classes,
  spoiler-blur) comes from `Detail.PlayableRow`, shared with the
  collection list and extras so the row families can't drift.
  """

  use MediaCentaurWeb, :html

  Module.register_attribute(__MODULE__, :storybook_status, persist: true)
  Module.register_attribute(__MODULE__, :storybook_reason, persist: true)

  @storybook_status :skip
  @storybook_reason "State matrix pinned by the detail_panel story's TV variations, which render this list inside the layout that gives its states meaning; shared row chrome pinned by the PlayableRow stories. A standalone story would duplicate those fixtures verbatim."

  import MediaCentaurWeb.LiveHelpers

  import MediaCentaurWeb.Components.Detail.PlayableRow,
    only: [blur_spoilers?: 2, row_class: 2, viewing?: 1]

  alias MediaCentaur.Format
  alias MediaCentaurWeb.Components.Detail.ExtrasSection
  alias MediaCentaurWeb.Components.Detail.Logic
  alias MediaCentaurWeb.Components.Detail.PlayableRow
  alias MediaCentaurWeb.ViewModel.EpisodeRow

  attr :seasons, :list,
    required: true,
    doc: "`[%MediaCentaurWeb.ViewModel.SeasonView{}]` from `SeriesDetail.compose/2`."

  attr :entity_id, :string, required: true
  attr :expanded_seasons, MapSet, required: true

  attr :expanded_item_details, MapSet,
    default: nil,
    doc: "leaf (episode) ids with open synopsis disclosures."

  attr :all_episode_details_open, :boolean,
    default: false,
    doc: "list-level episode-details toggle — ORed with `expanded_item_details` per row."

  attr :extras, :list,
    default: [],
    doc: "entity-level extras (pre-filtered via `Logic.entity_extras/1`), rendered after the seasons."

  attr :extra_progress_by_id, :map,
    default: %{},
    doc: "`%{Ecto.UUID.t() => WatchProgress.t()}` keyed by extra id."

  attr :on_play, :string, required: true
  attr :spoiler_free, :boolean, default: false
  attr :available, :boolean, default: true

  attr :series_tmdb_id, :string,
    default: nil,
    doc: "the series' TMDB id — the plan picker's target. nil makes the gaps inert."

  attr :acquisition?, :boolean,
    default: false,
    doc: "an indexer and a download client are ready; without them nothing here can download."

  attr :number_of_seasons, :integer,
    default: nil,
    doc:
      "TMDB's season count for the series — with the season list, it decides whether the picker " <>
        "still has anything to offer. nil is unknown, and the offer stands."

  def season_list(assigns) do
    ~H"""
    <div :if={@seasons != []} class="pt-3 space-y-3">
      <%!-- The list's first item: it changes how the list below reads, so
            it sits with the list, where its effect shows. The body enters
            on the resume episode (`entryDefaults`), so it is a stop only
            when climbing out of the first season. --%>
      <div class="flex justify-end">
        <button
          type="button"
          phx-click="toggle_all_episode_details"
          data-role="episode-details-toggle"
          data-nav-item
          tabindex="0"
          aria-pressed={to_string(@all_episode_details_open)}
          class={[
            "flex items-center gap-1.5 text-xs cursor-pointer rounded-md px-2 py-1 -my-1 pointer-coarse:min-h-12 pointer-coarse:my-0 pointer-coarse:px-3 transition-colors hover:bg-base-content/10",
            if(@all_episode_details_open,
              do: "text-base-content/70",
              else: "text-base-content/55 hover:text-base-content/70"
            )
          ]}
        >
          <.icon name="hero-bars-3-bottom-left-mini" class="size-3.5" />
          {if @all_episode_details_open, do: "Hide details", else: "Show details"}
        </button>
      </div>
      <.season_section
        :for={season_view <- @seasons}
        season={season_view}
        expanded={MapSet.member?(@expanded_seasons, season_view.season_number)}
        expanded_item_details={@expanded_item_details}
        all_episode_details_open={@all_episode_details_open}
        extra_progress_by_id={@extra_progress_by_id}
        entity_id={@entity_id}
        on_play={@on_play}
        spoiler_free={@spoiler_free}
        available={@available}
        actionable_gaps={@series_tmdb_id != nil && @acquisition?}
      />
      <%!-- The season list is a picture of what is on disk; seasons you
            don't own live in the plan picker on the other side of this
            link (2026-09-13 series-gap-download design, decision 12). It
            offers to fill an absence, so it goes away when there is none
            left to fill. --%>
      <div
        :if={
          @series_tmdb_id && @acquisition? && Logic.more_to_download?(@seasons, @number_of_seasons)
        }
        class="pt-1"
      >
        <%!-- The picker opens on this page (`Live.PlanHost`'s `plan_open`),
              never on Downloads: the page the detail is on is the plan's
              host too. --%>
        <button
          type="button"
          phx-click="plan_open"
          phx-value-tmdb_id={@series_tmdb_id}
          phx-value-tmdb_type="tv"
          class="inline-flex cursor-pointer items-center gap-1.5 text-xs text-base-content/55 hover:text-base-content transition-colors"
          data-role="download-more-link"
          data-nav-item
          tabindex="0"
        >
          <.icon name="hero-arrow-down-tray-mini" class="size-3.5" /> Download more of this show
        </button>
      </div>
      <ExtrasSection.extras_section
        extras={@extras}
        extra_progress_by_id={@extra_progress_by_id}
        entity_id={@entity_id}
        on_play={@on_play}
      />
    </div>
    """
  end

  # --- Season Section ---

  attr :season, :map,
    required: true,
    doc: "`%MediaCentaurWeb.ViewModel.SeasonView{}` — typed season bucket."

  attr :expanded, :boolean, required: true

  attr :expanded_item_details, MapSet,
    default: nil,
    doc: "leaf (episode) ids with open synopsis disclosures."

  attr :all_episode_details_open, :boolean, default: false

  attr :extra_progress_by_id, :map,
    default: %{},
    doc: "`%{Ecto.UUID.t() => WatchProgress.t()}` keyed by extra id."

  attr :entity_id, :string, required: true
  attr :on_play, :string, required: true
  attr :spoiler_free, :boolean, default: false
  attr :available, :boolean, default: true

  attr :actionable_gaps, :boolean,
    default: false,
    doc: "whether a missing-episode row in this season downloads that episode when clicked."

  defp season_section(assigns) do
    ~H"""
    <%!-- A disclosure (`Components.Disclosure`): LEFT anywhere inside
          collapses the season by finding this group's expanded head, which is
          also where the cursor lands (the rows it was standing on are about to
          go away). The id keeps morphdom from rebuilding the header across that
          patch, which would drop focus. Host-owned: `ModalState` resets the
          open seasons with each opening. The head wears the episode rows'
          chrome (`px-2 py-1.5 rounded`, the same hover fill) so the cursor
          ring has a box to sit around instead of hugging bare text; the
          negative margin keeps the list's rhythm where it was. --%>
    <.disclosure
      id={"season-#{@entity_id}-#{@season.season_number}"}
      open={@expanded}
      event="toggle_season"
      phx-value-season={@season.season_number}
      variant={:bare}
      head_class="flex items-baseline gap-2 w-full text-left text-sm font-medium text-base-content/70 hover:text-base-content px-2 py-1.5 -my-1.5 pointer-coarse:py-3.5 pointer-coarse:my-0 rounded hover:bg-base-content/5"
      caret_class="size-4 self-center"
      body_class="mt-1"
    >
      <:head>
        <span>{@season.name || "Season #{@season.season_number}"}</span>
        <span class="flex-1" />
        <span
          :if={@season.kind == :library && !season_complete?(@season)}
          class="text-xs text-base-content/55 tabular-nums"
        >
          {season_progress_label(@season.watched_count, @season.total_count)}
        </span>
        <.icon
          :if={@season.kind == :library && season_complete?(@season)}
          name="hero-check-mini"
          class="size-3.5 self-center text-success"
        />
        <span :if={@season.kind == :future} class="text-xs text-base-content/55">
          upcoming
        </span>
      </:head>
      <.season_item
        :for={item <- @season.items}
        id={"episode-#{@entity_id}-#{@season.season_number}-#{item_episode_number(item)}"}
        item={item}
        details_open={
          @all_episode_details_open ||
            (match?(%EpisodeRow.Library{}, item) &&
               MapSet.member?(@expanded_item_details || MapSet.new(), item.episode.id))
        }
        entity_id={@entity_id}
        on_play={@on_play}
        spoiler_free={@spoiler_free}
        available={@available}
        actionable_gaps={@actionable_gaps}
      />
      <ExtrasSection.extras_section
        extras={@season.extras}
        extra_progress_by_id={@extra_progress_by_id}
        entity_id={@entity_id}
        on_play={@on_play}
        class="pt-2"
      />
    </.disclosure>
    """
  end

  # --- Season item dispatch ---
  #
  # Pattern-matches on the `EpisodeRow` struct type. No tuple
  # ADTs, no shape-guessing — the typed contract IS the dispatch
  # criterion.

  attr :item, :map, required: true, doc: "%EpisodeRow.{Library | Missing | Upcoming}{}"
  attr :details_open, :boolean, default: false
  attr :entity_id, :string, required: true
  attr :on_play, :string, required: true
  attr :spoiler_free, :boolean, default: false
  attr :available, :boolean, default: true
  attr :actionable_gaps, :boolean, default: false

  attr :id, :string, required: true, doc: "stable DOM id for the row (UIDR-012)."

  defp season_item(%{item: %EpisodeRow.Library{}} = assigns) do
    ~H"""
    <.episode_row
      id={@id}
      item={@item}
      details_open={@details_open}
      entity_id={@entity_id}
      on_play={@on_play}
      spoiler_free={@spoiler_free}
      available={@available}
    />
    """
  end

  defp season_item(%{item: %EpisodeRow.Missing{}} = assigns) do
    ~H"""
    <.missing_episode_row id={@id} item={@item} actionable={@actionable_gaps} />
    """
  end

  defp season_item(%{item: %EpisodeRow.InFlight{}} = assigns) do
    ~H"""
    <.in_flight_episode_row id={@id} item={@item} />
    """
  end

  defp season_item(%{item: %EpisodeRow.Upcoming{}} = assigns) do
    ~H"""
    <.upcoming_episode_row id={@id} item={@item} />
    """
  end

  # --- Episode Row ---

  attr :item, :map,
    required: true,
    doc: "`%MediaCentaurWeb.ViewModel.EpisodeRow.Library{}` — typed library episode."

  attr :details_open, :boolean,
    default: false,
    doc: "whether the synopsis/thumbnail disclosure below the dense row is open."

  attr :entity_id, :string, required: true
  attr :on_play, :string, required: true
  attr :spoiler_free, :boolean, default: false
  attr :available, :boolean, default: true

  # Dense one-line row (2026-08-04 orientation design): number · title ·
  # runtime · watched toggle. Synopsis + thumbnail render only behind the
  # per-row disclosure — the list is an index, not a reading surface.
  # Episodes in one file are ordinary rows that say so: Play starts that
  # file and the watched control marks it, whichever row is pressed.
  attr :id, :string, required: true, doc: "stable DOM id for the row (UIDR-012)."

  defp episode_row(assigns) do
    assigns =
      assigns
      |> assign(:episode, assigns.item.episode)
      |> assign(:season_number, assigns.item.season_number)
      |> assign(:progress, assigns.item.progress)
      |> assign(:is_resume_target, assigns.item.is_resume_target)
      |> assign(:thumbnail, image_url(assigns.item.episode, "thumb"))

    ~H"""
    <div
      id={@id}
      class={[
        "px-2 py-1.5 pointer-coarse:py-3 rounded cursor-pointer hover:bg-base-content/5",
        row_class(@progress, @is_resume_target)
      ]}
      data-role="episode-row"
      data-resume-target={@is_resume_target || nil}
      phx-click={@on_play}
      phx-value-id={@episode.id}
      data-nav-item
      tabindex="0"
    >
      <div class="flex items-center gap-3 text-sm">
        <span class={[
          "w-6 flex-shrink-0 text-right font-mono text-xs tabular-nums",
          if(@is_resume_target, do: "text-primary font-semibold", else: "text-base-content/55")
        ]}>
          {@episode.episode_number}
        </span>
        <%!-- The shared-file words sit beside the name, and under it in a
              compact window, where the name needs the width. --%>
        <div class="flex-1 min-w-0 flex items-baseline gap-3 max-compact:flex-col max-compact:items-stretch max-compact:gap-0">
          <span class={[
            "flex-1 max-compact:flex-none min-w-0 truncate text-base-content/90",
            blur_spoilers?(@spoiler_free, @progress) && "spoiler-blur"
          ]}>
            {@episode.name || "—"}
          </span>
          <span
            :if={shared_file?(@item)}
            data-role="shared-file"
            class="flex-shrink-0 text-xs text-base-content/55 tabular-nums"
          >
            {Format.episode_numbers(
              @item.playable_item.episode_number,
              @item.playable_item.episode_count
            )} in one file
          </span>
        </div>
        <button
          :if={@thumbnail || @episode.description}
          type="button"
          phx-click="toggle_item_details"
          phx-value-item-id={@episode.id}
          data-nav-sub-item
          class="flex-shrink-0 p-1.5 -m-1 pointer-coarse:size-12 pointer-coarse:p-0 pointer-coarse:-m-3 pointer-coarse:inline-grid pointer-coarse:place-items-center rounded-md cursor-pointer text-base-content/55 hover:text-base-content/70 hover:bg-base-content/10 transition-colors"
          aria-expanded={to_string(@details_open)}
          aria-label={if @details_open, do: "Hide episode details", else: "Show episode details"}
        >
          <.icon
            name={if @details_open, do: "hero-chevron-up-mini", else: "hero-chevron-down-mini"}
            class="size-4"
          />
        </button>
        <PlayableRow.watched_toggle
          event="toggle_watched"
          progress={@progress}
          duration_seconds={@episode.duration_seconds}
          phx-value-entity-id={@entity_id}
          phx-value-container-type="episode"
          phx-value-container-id={@episode.id}
        />
      </div>
      <div
        :if={@details_open && (@thumbnail || @episode.description)}
        class="mt-2 ml-9 mb-1 flex items-start gap-3"
      >
        <img
          :if={@thumbnail && @available}
          src={sized_image_url(@thumbnail, 240)}
          class={[
            "w-28 aspect-video rounded object-cover object-top flex-shrink-0",
            blur_spoilers?(@spoiler_free, @progress) && "spoiler-blur"
          ]}
        />
        <p
          :if={@episode.description}
          class={[
            "text-xs text-base-content/55 leading-relaxed",
            blur_spoilers?(@spoiler_free, @progress) && "spoiler-blur"
          ]}
        >
          {@episode.description}
        </p>
      </div>
      <PlayableRow.progress_underline :if={viewing?(@progress)} progress={@progress} class="ml-9" />
    </div>
    """
  end

  # --- Missing Episode Row ---

  attr :item, :map,
    required: true,
    doc: "`%MediaCentaurWeb.ViewModel.EpisodeRow.Missing{}`"

  attr :id, :string, required: true, doc: "stable DOM id for the row (UIDR-012)."

  attr :actionable, :boolean,
    required: true,
    doc:
      "whether clicking the row downloads the episode — a TMDB id plus a configured indexer and client. An inert row is not focusable, the same rule `upcoming_episode_row/1` follows."

  defp missing_episode_row(assigns) do
    ~H"""
    <div
      id={@id}
      class={[
        "p-2 rounded group",
        if(@actionable,
          do:
            "opacity-40 cursor-pointer transition-all hover:opacity-100 hover:bg-base-content/10 " <>
              "focus-visible:opacity-100 focus-visible:bg-base-content/10",
          else: "opacity-30"
        )
      ]}
      data-role="missing-episode-row"
      data-nav-item={@actionable}
      tabindex={@actionable && "0"}
      phx-click={@actionable && "download_missing_episode"}
      phx-value-season={@actionable && @item.season_number}
      phx-value-episode={@actionable && @item.episode_number}
    >
      <div class="flex items-center gap-3 text-sm">
        <span class="w-6 flex-shrink-0 text-right text-base-content/55 font-mono text-xs tabular-nums">
          {@item.episode_number}
        </span>
        <span class="flex-1 min-w-0 truncate text-base-content/70 italic">
          {@item.title || "Episode #{@item.episode_number}"}
        </span>
        <%!-- Only a fresh gap says when it aired. On a series that ended
              decades ago the date is noise: the row being a gap rather
              than an upcoming one already says it aired. --%>
        <.badge
          :if={Logic.recently_aired?(@item.air_date)}
          variant="ghost"
          size="sm"
          class="gap-1 flex-shrink-0"
        >
          <.icon name="hero-calendar-mini" class="size-3" />
          {Logic.upcoming_pill_copy(@item)}
        </.badge>
        <.icon
          :if={@actionable}
          name="hero-arrow-down-tray-mini"
          class="size-3.5 flex-shrink-0 text-base-content/40 transition-colors group-hover:text-primary group-focus-visible:text-primary"
        />
      </div>
    </div>
    """
  end

  # --- In-Flight Episode Row ---
  #
  # An aired episode something is already fetching. It carries the same
  # dim treatment as a gap — you still don't have it — but no hover lift,
  # no `data-nav-item` and no click, because there is nothing to do with
  # it. When the claim goes (the download was stopped) it becomes a
  # missing row again; when the file lands it becomes a library row.

  attr :item, :map,
    required: true,
    doc: "`%MediaCentaurWeb.ViewModel.EpisodeRow.InFlight{}`"

  attr :id, :string, required: true, doc: "stable DOM id for the row (UIDR-012)."

  defp in_flight_episode_row(assigns) do
    ~H"""
    <div id={@id} class="p-2 rounded opacity-50" data-role="in-flight-episode-row">
      <div class="flex items-center gap-3 text-sm">
        <span class="w-6 flex-shrink-0 text-right text-base-content/55 font-mono text-xs tabular-nums">
          {@item.episode_number}
        </span>
        <span class="flex-1 min-w-0 truncate text-base-content/70 italic">
          {@item.title || "Episode #{@item.episode_number}"}
        </span>
        <.badge variant="ghost" size="sm" class="gap-1 flex-shrink-0">
          <.icon name="hero-arrow-down-tray-mini" class="size-3 motion-safe:animate-pulse" />
          Downloading
        </.badge>
      </div>
    </div>
    """
  end

  # --- Upcoming Episode Row ---
  #
  # Visual contract (per `defaults/storybook` `:tv_series_with_upcoming_inline`
  # and siblings): muted opacity, no thumbnail, no description, no
  # watched toggle, no `phx-click` (not actionable in v1). Right-side
  # date pill carries the air-date copy. `data-nav-item` is omitted —
  # the row isn't focusable until it becomes clickable.

  attr :item, :map,
    required: true,
    doc: "`%MediaCentaurWeb.ViewModel.EpisodeRow.Upcoming{}`"

  attr :id, :string, required: true, doc: "stable DOM id for the row (UIDR-012)."

  defp upcoming_episode_row(assigns) do
    ~H"""
    <div id={@id} class="p-2 rounded opacity-60" data-role="upcoming-episode-row">
      <div class="flex items-center gap-3 text-sm">
        <span class="w-6 flex-shrink-0 text-right text-base-content/55 font-mono text-xs tabular-nums">
          {@item.episode_number}
        </span>
        <span class="flex-1 min-w-0 truncate text-base-content/70">
          {@item.title || "Episode #{@item.episode_number}"}
        </span>
        <div class="flex items-center gap-2 flex-shrink-0">
          <.badge variant="ghost" size="sm" class="gap-1">
            <.icon name="hero-calendar-mini" class="size-3" />
            {Logic.upcoming_pill_copy(@item)}
          </.badge>
        </div>
      </div>
    </div>
    """
  end

  # --- Helpers ---

  defp shared_file?(%{playable_item: %{episode_count: count}}), do: count > 1
  defp shared_file?(_item), do: false

  # A complete season shows only the check icon — no "watched" label
  # next to it (the label renders exclusively for incomplete seasons).
  defp season_complete?(%{watched_count: watched, total_count: total}),
    do: watched == total and (total || 0) > 0

  defp season_progress_label(watched, total), do: "#{total - watched} remaining"

  # The three item kinds carry the episode number in two places.
  defp item_episode_number(%{episode: %{episode_number: number}}), do: number
  defp item_episode_number(%{episode_number: number}), do: number
end
