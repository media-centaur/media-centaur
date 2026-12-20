defmodule MediaCentaurWeb.Components.Title.TrackingControls do
  @moduledoc """
  What a listed title shows beside its release dates (spec 2026-09-14,
  UIDR-042): up to two compact switches over the one record,
  `Watchlist.TitleIntent`.

  * **Track release dates** — on at Follow and above. The app keeps the
    title's calendar and its next release shows on the watchlist.
    Rendered only while a release is ahead (`release_ahead?`): an
    unreleased movie, or any series.
  * **Auto-grab** — on at Grab. When a release drops the app plans it;
    whether the plan commits by itself or waits for approval is the
    approval policy the person's planning mode maps to
    (`Settings.Preferences.PlanningMode.approval_policy/1`), the same
    answer the Download button gives — the host maps it once and passes
    the policy. Auto-grab implies the calendar, so while it is on the
    Track switch stays on and takes no click.

  The block is drawn for a title the library does not hold — the title
  detail's tracking card (UIDR-042, amended 2026-11-08); an owned
  title's switches are the Watchlist page's. A title with no record
  shows Ignore (UIDR-039 as amended), and an ignored title shows the
  line saying the Feed hides it beside **Stop ignoring**, which sets the
  title Off — no record — through the same `set_rung` (`choice="off"`);
  listing it from the bookmark is the other way off the rung.
  `control_form/1` is that rule; `rows/1` decides which switches a
  listed title gets.

  The plan modal's empty board draws the block too (`unlisted:
  :controls`): there the person asked for the title and nothing was
  found, so the switches show at every rung and either one lists it —
  no bookmark first, no Ignore.

  Each switch is `Components.Switch` in its leading layout, narrow enough
  to sit beside the dates readout. A click pushes `set_rung` with
  `phx-value-choice` — the rung the switch sets (`track_choice/1`,
  `grab_choice/2`), never a toggle the host has to interpret — and
  `phx-value-ref`; a switch with no rung to set is held. A list row
  never wears the switches — it shows its rung as a quiet marker and
  opens its modal to change them.
  """

  use Phoenix.Component

  alias MediaCentaur.Watchlist.TitleIntent
  alias MediaCentaur.TMDB.Title
  alias MediaCentaurWeb.Components.Switch

  import MediaCentaurWeb.CoreComponents, only: [button: 1]

  attr :id, :string, required: true

  attr :ref, :string,
    required: true,
    doc: "the title's `MediaCentaurWeb.TitleRef.param/1`, carried on every click"

  attr :rung, :atom,
    values: [nil, :ignored, :list, :follow, :grab],
    default: nil,
    doc: "the rung the title's intent sits at; nil means the title is Off — no record"

  attr :media_type, :atom, values: [:movie, :tv_series], required: true

  attr :release_ahead?, :boolean,
    required: true,
    doc:
      "a release is still to come (`Title.Logic.release_ahead?/2`); the Track switch renders only then. For a series, until its TMDB record is settled."

  attr :approval_policy, :string,
    values: ["automatic", "review"],
    required: true,
    doc:
      "what a tracking plan is stamped with — `PlanningMode.approval_policy/1` of the person's planning mode; whether an auto-grab asks first"

  attr :acquisition?, :boolean,
    required: true,
    doc: "an indexer and a download client are ready; without them auto-grab downloads nothing"

  attr :auto_grab?, :boolean,
    default: true,
    doc:
      "the downloads feature is on (ADR-081); off, Auto-grab is not offered — a title already at it keeps the row so it can be stepped down"

  attr :unlisted, :atom,
    values: [:ignore, :controls],
    default: :ignore,
    doc:
      "what a title off the list shows: `:ignore` — Ignore, or the ignored line (the title detail, where the bookmark lists it); `:controls` — the switches, either of which lists it (the plan modal's empty board)"

  attr :class, :string, default: nil

  def tracking_controls(assigns) do
    rows = rows(assigns)
    assigns = assign(assigns, form: control_form(assigns.rung, assigns.unlisted), rows: rows)

    ~H"""
    <div
      id={@id}
      class={["space-y-2", @class]}
      data-component="tracking-controls"
      data-rung={@rung || :off}
      data-form={@form}
    >
      <div :if={@form == :ignore} class="flex items-center justify-between gap-3">
        <p class="text-sm text-base-content/70">{ignore_line()}</p>
        <.button
          id={"#{@id}-ignore"}
          variant="neutral"
          size="xs"
          class="shrink-0"
          phx-click="set_rung"
          phx-value-choice="ignored"
          phx-value-ref={@ref}
          data-nav-item
          tabindex="0"
        >
          {ignore_label()}
        </.button>
      </div>
      <div :if={@form == :ignored} class="flex items-center justify-between gap-3">
        <p class="text-sm text-base-content/70">{ignored_line()}</p>
        <.button
          id={"#{@id}-unignore"}
          variant="neutral"
          size="xs"
          class="shrink-0"
          phx-click="set_rung"
          phx-value-choice="off"
          phx-value-ref={@ref}
          data-nav-item
          tabindex="0"
        >
          {unignore_label()}
        </.button>
      </div>
      <div :if={@form == :controls} class="space-y-1">
        <.track_switch
          :if={:track in @rows}
          id={"#{@id}-track"}
          ref={@ref}
          rung={@rung}
          media_type={@media_type}
        />
        <Switch.switch
          :if={:grab in @rows}
          id={"#{@id}-grab"}
          label="Auto-grab"
          description={grab_description(@media_type, @approval_policy)}
          checked={TitleIntent.grabs?(@rung)}
          event="set_rung"
          values={%{"choice" => grab_choice(@rung, @rows), "ref" => @ref}}
          class="-mx-2 px-2 py-1.5"
        />
      </div>
      <p
        :if={@form == :controls and :grab in @rows and !@acquisition?}
        id={"#{@id}-acquisition-note"}
        class="text-xs text-base-content/55"
      >
        <%= if @auto_grab? do %>
          Auto-grab downloads nothing until an indexer and a download client are set up under Settings → Acquisition.
        <% else %>
          Auto-grab downloads nothing while Downloads is off under Settings → Feature Flags.
        <% end %>
      </p>
    </div>
    """
  end

  attr :id, :string, required: true
  attr :ref, :string, required: true, doc: "the title's `MediaCentaurWeb.TitleRef.param/1`"

  attr :rung, :atom,
    values: [nil, :ignored, :list, :follow, :grab],
    default: nil,
    doc: "the title's rung; from Off or Ignored the switch lists it at Follow"

  attr :media_type, :atom, values: [:movie, :tv_series], required: true

  attr :compact, :boolean,
    default: false,
    doc:
      "the label alone, one line tall, its description as the hover tip — for a row of buttons (the finish prompt)"

  @doc """
  The Track release dates switch alone: drawn by `tracking_controls/1`
  and by the finish prompt for a show the person is caught up on
  (UIDR-052), where the title may not be on the list yet. In the block
  its description sits under the label; `compact` keeps the switch the
  height of the buttons beside it and moves the line to `data-tip`.
  """
  def track_switch(assigns) do
    assigns = assign(assigns, :description, track_description(assigns.media_type, assigns.rung))

    ~H"""
    <Switch.switch
      id={@id}
      label="Track release dates"
      description={!@compact && @description}
      checked={TitleIntent.follows_releases?(@rung)}
      event={track_choice(@rung) && "set_rung"}
      values={%{"choice" => track_choice(@rung), "ref" => @ref}}
      class={if @compact, do: "px-2 py-1.5", else: "-mx-2 px-2 py-1.5"}
      data-tip={@compact && @description}
    />
    """
  end

  @doc """
  Which form the block takes (UIDR-039): `:ignore` for a title with no
  record — the bookmark in the action strip is its verb, and Ignore is
  offered here; `:ignored` — the one line saying the Feed hides it;
  `:controls` — the switches — for a title on the list.
  """
  @spec control_form(TitleIntent.rung() | nil) :: :ignore | :ignored | :controls
  def control_form(rung), do: control_form(rung, :ignore)

  @doc """
  `control_form/1` for a surface that says what a title off the list
  shows (`unlisted`): `:controls` gives it the switches whatever its
  rung — the person asked for the title there, so Ignore is not the
  offer, and either switch lists it.
  """
  @spec control_form(TitleIntent.rung() | nil, :ignore | :controls) :: :ignore | :ignored | :controls
  def control_form(_rung, :controls), do: :controls
  def control_form(nil, :ignore), do: :ignore
  def control_form(:ignored, :ignore), do: :ignored
  def control_form(_listed, :ignore), do: :controls

  @doc """
  Which switches a listed title gets. A movie that is out has nothing
  left to be told about: Auto-grab only — which keeps searching until a
  release exists, unlike the Download button. A movie with a release
  ahead, and any series: both. While the downloads feature is
  off (`auto_grab?: false`) Auto-grab is not offered, except to a title
  already at it, which keeps the row so it can be stepped down.
  """
  @spec rows(%{
          required(:media_type) => Title.media_type(),
          required(:release_ahead?) => boolean(),
          optional(atom()) => term()
        }) :: [:track | :grab]
  def rows(%{media_type: :movie, release_ahead?: false} = title), do: grab_row(title)
  def rows(movie_ahead_or_series), do: [:track | grab_row(movie_ahead_or_series)]

  defp grab_row(title) do
    if Map.get(title, :auto_grab?, true) or Map.get(title, :rung) == :grab, do: [:grab], else: []
  end

  @doc """
  What the Track switch sets: Follow from Off, Ignored or List, List from
  Follow; nothing at Grab, which holds it on.
  """
  @spec track_choice(TitleIntent.rung() | nil) :: String.t() | nil
  def track_choice(rung) when rung in [nil, :ignored, :list], do: "follow"
  def track_choice(:follow), do: "list"
  def track_choice(:grab), do: nil

  @doc """
  What the Auto-grab switch sets: Grab from below; from Grab, back to
  Follow when the Track switch is there to show it, else List — turning
  off the only switch shown leaves the title plainly listed.
  """
  @spec grab_choice(TitleIntent.rung() | nil, [:track | :grab]) :: String.t()
  def grab_choice(:grab, rows), do: if(:track in rows, do: "follow", else: "list")
  def grab_choice(_below_grab, _rows), do: "grab"

  @doc "The Track switch's line: which dates the watchlist carries, or that auto-grab holds it on."
  @spec track_description(Title.media_type(), TitleIntent.rung()) :: String.t()
  def track_description(_media_type, :grab), do: "Stays on while auto-grab is on."

  def track_description(:movie, _rung),
    do:
      "Its theatrical, digital and disc dates, as TMDB posts them. The next one shows on your watchlist."

  def track_description(:tv_series, _rung),
    do: "Its new episodes' air dates, as TMDB posts them. The next one shows on your watchlist."

  @doc "The Auto-grab switch's line: what a drop does under the approval policy."
  @spec grab_description(Title.media_type(), String.t()) :: String.t()
  def grab_description(:movie, "automatic"), do: "Downloads when it drops."
  def grab_description(:movie, "review"), do: "Plans when it drops and waits for your approval."
  def grab_description(:tv_series, "automatic"), do: "Downloads episodes as they air."

  def grab_description(:tv_series, "review"),
    do: "Plans episodes as they air and waits for your approval."

  @doc "The line an ignored title shows in place of the switches."
  @spec ignored_line() :: String.t()
  def ignored_line, do: "Hidden from the Feed and from Search's shelves."

  @doc "The unlisted form's line: what Ignore does."
  @spec ignore_line() :: String.t()
  def ignore_line, do: "Not for you? Hide it from the Feed and Search's shelves."

  @doc "The unlisted form's button."
  @spec ignore_label() :: String.t()
  def ignore_label, do: "Ignore"

  @doc "The button beside it: back to no record, so the Feed shows the title again."
  @spec unignore_label() :: String.t()
  def unignore_label, do: "Stop ignoring"
end
