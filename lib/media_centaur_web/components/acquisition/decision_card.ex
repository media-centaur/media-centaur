defmodule MediaCentaurWeb.Components.Acquisition.DecisionCard do
  @moduledoc """
  Renders the alternatives picker shown on a pursuit detail page when
  the pursuit's `awaiting_decision_at` flag is set. Each alternative
  carries a "Try this one" button that the LiveView wires to
  `Acquisition.pick_alternative/3`, which records the pick through
  `Commands.PickTarget`; the grab follows in its own job.
  """

  use Phoenix.Component

  import MediaCentaurWeb.CoreComponents, only: [button: 1, icon: 1, armed_button: 1]

  alias MediaCentaur.Acquisition.ViewModels.{Alternative, DecisionCard}
  alias MediaCentaur.Search.ReleaseCoverage
  alias MediaCentaurWeb.Components.Acquisition.ReleaseFacts

  attr :vm, DecisionCard, required: true

  attr :on_cancel, :string,
    default: nil,
    doc:
      "Event to fire when the user clicks Cancel pursuit. When set, a Cancel button " <>
        "renders in the action row alongside Search Prowlarr again. The Decision card " <>
        "is the single home for all decision-related actions when the pursuit is " <>
        "awaiting a decision — the Activity card is suppressed in that case by the modal."

  attr :withdrawal, :atom,
    default: nil,
    values: [nil, :keep, :skip, :search],
    doc:
      "What not picking leads to (`Pursuits.withdrawal/1`): the release in hand is kept, the " <>
        "episode only a pack has is skipped, or the search goes on. Nil draws no button."

  attr :cancel_armed, :boolean, default: false, doc: "Cancel download is one click from firing."

  def decision_card(assigns) do
    ~H"""
    <%!-- Single card carrying everything decision-related for a pursuit
          that's awaiting a decision. The Activity card is suppressed in
          this case by the modal renderer, so this card owns the heading,
          prompt, alternatives (or empty state), and all actions —
          Cancel download, the way out without picking and Search Prowlarr
          again live together in one action row. --%>
    <section
      data-nav-zone="pursuit_decision"
      class="glass-surface rounded-xl p-5 space-y-4 border-warning/40"
    >
      <p class="text-sm text-base-content/80">{@vm.prompt}</p>

      <%!-- The literal Prowlarr queries the alternatives below came from
            (or that "Search Prowlarr again" will re-run). Always shown
            when the card has them — keeps the search anchored to actual
            strings the user can verify, including while loading. --%>
      <div :if={@vm.search_queries != []} class="text-xs text-base-content/60 space-y-0.5">
        <div class="text-base-content/55">{search_label(@vm.search_queries)}</div>
        <ul class="space-y-0.5">
          <li
            :for={query <- @vm.search_queries}
            class="font-mono text-base-content/80 truncate"
            data-tip={query}
          >
            {query}
          </li>
        </ul>
      </div>

      <%= cond do %>
        <% @vm.loading? -> %>
          <div class="flex items-center gap-2 text-sm text-base-content/60">
            <.icon name="hero-arrow-path" class="size-4 animate-spin" /> Searching for alternatives…
          </div>
        <% @vm.alternatives == [] -> %>
          <%!-- The empty card says which of two things happened: the
                search found nothing, or it found releases and none can
                be offered — and then why (UIDR-034). --%>
          <p class="text-sm text-base-content/60">
            {@vm.left_out || "The search found no releases."} Search Prowlarr again to look for new ones.
          </p>
        <% true -> %>
          <ul class="space-y-2">
            <li :for={alt <- @vm.alternatives} id={"decision-alternative-#{alt.guid}"}>
              <.alternative_row pursuit_id={@vm.pursuit_id} alt={alt} />
            </li>
          </ul>
          <p :if={@vm.left_out} class="text-xs text-base-content/60">{@vm.left_out}</p>
      <% end %>

      <%!-- Unified action row. Cancel is always available; Search again
            shows only in the empty-alternatives branch (no point
            "searching again" while we already are or when results just
            arrived). Loading state shows neither — wait for the search
            to settle first. --%>
      <div
        :if={!@vm.loading? && (@on_cancel || @withdrawal || @vm.alternatives == [])}
        class="flex flex-wrap justify-end gap-2 pt-1"
      >
        <.armed_button
          :if={@on_cancel}
          armed={@cancel_armed}
          event={@on_cancel}
          armed_label="Press again to cancel this download"
          variant="dismiss"
        >
          Cancel download
        </.armed_button>
        <.button
          :if={@withdrawal}
          variant="neutral"
          size="sm"
          phx-click="withdraw_decision"
          data-nav-item
          tabindex="0"
        >
          {withdrawal_label(@withdrawal)}
        </.button>
        <.button
          :if={@vm.alternatives == []}
          variant="action"
          size="sm"
          phx-click="refresh_alternatives"
          data-nav-item
          tabindex="0"
        >
          <.icon name="hero-arrow-path-mini" class="size-4" /> Search Prowlarr again
        </.button>
      </div>
    </section>
    """
  end

  attr :pursuit_id, :string, required: true
  attr :alt, Alternative, required: true

  defp alternative_row(assigns) do
    assigns = assign(assigns, :pack_label, pack_label(assigns.alt.scope))

    ~H"""
    <div class="glass-inset rounded-lg p-3 flex items-center gap-3">
      <%!-- A pack is shown as one: picking it downloads more than the
            episode, and the user should know that before "Try this one". --%>
      <span
        :if={@pack_label}
        class="shrink-0 text-xs uppercase tracking-wider text-base-content/55"
      >
        {@pack_label}
      </span>
      <%!-- A flagged release is listed, not hidden: the person choosing
            sees the flag before picking it. A status label is plain
            coloured text, never a badge. --%>
      <span :if={@alt.suspicious?} class="shrink-0 text-xs text-warning">
        Flagged suspicious
      </span>
      <span :if={@alt.misnumbered?} class="shrink-0 text-xs text-warning">
        Carries another episode's title
      </span>
      <ReleaseFacts.release_facts entry={
        %ReleaseFacts.Entry{
          title: @alt.title,
          quality: @alt.quality,
          size_bytes: @alt.size_bytes,
          seeders: @alt.seeders,
          indexer: @alt.indexer,
          failed_before?: @alt.failed_before?
        }
      } />
      <.button
        variant="action"
        size="sm"
        phx-click="pick_alternative"
        phx-value-pursuit-id={@pursuit_id}
        phx-value-guid={@alt.guid}
        phx-value-label={@alt.title}
        data-nav-item
        tabindex="0"
      >
        Try this one
      </.button>
    </div>
    """
  end

  defp withdrawal_label(:keep), do: "Keep this release"
  defp withdrawal_label(:skip), do: "Skip, do not download the pack"
  defp withdrawal_label(:search), do: "Let the app pick"

  defp search_label([_]), do: "Search query"
  defp search_label(_), do: "Search queries"

  # Only a release wider than one episode gets a label; a single, an
  # unclassifiable name, or a movie (no scope) reads as itself.
  defp pack_label(nil), do: nil
  defp pack_label(:unknown), do: nil
  defp pack_label({:episode, _season, _episode}), do: nil
  defp pack_label(scope), do: ReleaseCoverage.scope_label(scope)
end
