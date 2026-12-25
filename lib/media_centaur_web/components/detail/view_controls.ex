defmodule MediaCentaurWeb.Components.Detail.ViewControls do
  @moduledoc """
  The controls sharing the action row with the primary (UIDR-043): the
  one view control, the bookmark, Review and the Manage cog — each present by what the detail's facts say.

  ## The view control

  One slot, named for its destination, never "Back". `Detail.Logic.secondary_view/2`
  decides where it leads from the subject's type and extras: Cast on
  the main view when the subject has a cast; back to the body from
  anywhere else, labelled for that body (`body_label/1` — "Episodes",
  "Movies", "Extras", "Overview"); nothing when the current view is the
  only one. An unowned title has no views, so no control.

  ## Manage

  The cog after everything else, only for an owned title (its files).
  It keeps its label while Manage is open (`aria-pressed`); the way out
  is the view control named for its destination.

  ## Bookmark, Review

  Any title with a TMDB identity gets the
  bookmark (`Title.WatchlistToggle`, UIDR-039) firing `set_rung` with
  the `choice` the control decided and the title's `ref`, and, when the
  friend network is on (`review?`), the pencil that opens the Review
  modal (`review_open`). Once the reader has reviewed the title
  (`Title.Logic.own_review/1`) the pencil reads "Edit your review" at
  full opacity — the one control that edits it (UIDR-036). The residue —
  an owned entity with no TMDB identity — gets neither.
  """

  use MediaCentaurWeb, :html

  alias MediaCentaurWeb.Components.Detail.Logic
  alias MediaCentaurWeb.Components.Title.Detail, as: TitleDetail
  alias MediaCentaurWeb.Components.Title.Logic, as: TitleLogic
  alias MediaCentaurWeb.Components.Title.WatchlistToggle
  alias MediaCentaurWeb.TitleRef

  attr :detail, TitleDetail, required: true

  attr :view, :atom,
    required: true,
    values: [:main, :cast, :info],
    doc: "the showing view."

  attr :review?, :boolean,
    default: false,
    doc:
      "whether the Review control is offered — the hosts pass `:social in @features`, the Social feature's flag (ADR-081)."

  def view_controls(assigns) do
    detail = assigns.detail
    entity = detail.library && Logic.controls_entity(detail.library)

    assigns =
      assigns
      |> assign(:entity, entity)
      |> assign(:destination, entity && Logic.secondary_view(entity, assigns.view))
      |> assign(:ref, detail.ref && TitleRef.param(detail.ref))
      |> assign(:reviewed?, TitleLogic.own_review(detail.social_activity) != nil)

    ~H"""
    <.view_button
      :if={@destination == :main}
      view="main"
      icon="hero-bars-3-bottom-left-mini"
    >
      {Logic.body_label(@entity)}
    </.view_button>
    <.view_button :if={@destination == :cast} view="cast" icon="hero-user-group-mini">
      Cast
    </.view_button>
    <WatchlistToggle.watchlist_toggle
      :if={@ref}
      id="detail-watchlist-toggle"
      rung={@detail.rung}
      event="set_rung"
      phx-value-ref={@ref}
    />
    <.button
      :if={@review? && @ref}
      id="detail-review"
      variant="dismiss"
      size="sm"
      shape="circle"
      class={[
        "ml-1 transition-opacity",
        if(@reviewed?, do: "opacity-100", else: "opacity-60 hover:opacity-100")
      ]}
      phx-click="review_open"
      data-nav-item
      tabindex="0"
      data-tip={if @reviewed?, do: "Edit your review", else: "Review"}
      aria-label={if @reviewed?, do: "Edit your review", else: "Review"}
    >
      <.icon name="hero-pencil-square" class="size-5" />
    </.button>
    <.button
      :if={@entity}
      variant="dismiss"
      size="sm"
      shape="circle"
      class="ml-1 opacity-60 hover:opacity-100 transition-opacity"
      phx-click="select_detail_view"
      phx-value-view={if @view == :info, do: "main", else: "info"}
      data-role="manage-toggle"
      data-nav-item
      tabindex="0"
      aria-pressed={to_string(@view == :info)}
      aria-label="Manage"
      data-tip="Manage"
    >
      <.icon name="hero-cog-6-tooth-mini" class="size-5" />
    </.button>
    """
  end

  attr :view, :string, required: true, doc: "the view this button selects, as a URL value."
  attr :icon, :string, required: true
  slot :inner_block, required: true

  defp view_button(assigns) do
    ~H"""
    <.button
      variant="secondary"
      size="sm"
      phx-click="select_detail_view"
      phx-value-view={@view}
      data-role="view-control"
      data-nav-item
      tabindex="0"
    >
      <.icon name={@icon} class="size-4" />
      {render_slot(@inner_block)}
    </.button>
    """
  end
end
