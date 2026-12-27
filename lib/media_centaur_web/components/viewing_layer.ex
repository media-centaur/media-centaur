defmodule MediaCentaurWeb.Components.ViewingLayer do
  @moduledoc """
  The viewing layer: the host's page as a remote player's OSD
  (`campaigns/remote-players.md`, M5; mockup direction 3, *scrim and
  seek bar*). The device's mpv draws nothing, so the page over the video
  draws what the desktop's mpv and its bundled scripts draw there — from
  one `Playback.Viewing`.

    * **The bar**: a bottom scrim, the title and episode line, the clock at
      both ends of a full-width seek bar with chapter ticks and a handle.
      On screen while paused and for a few seconds after a key
      (`bar_shown?`), with a pause glyph in the centre while paused, and
      while paused an "Audio, subtitles & picture" button under the seek bar — the
      track menu on a remote without a Menu key. A coarse pointer does not
      get that button: its touch deck carries the menu's button whenever
      the bar is up.
    * **The prompt**: Skip Intro or Next Episode (`viewing.prompt`) as the
      primary button at the top right with its key hint — the layer's one
      nav item, so SELECT activates it (`viewing_prompt`).
    * **The subtitle line**: `viewing.subtitle_text`, centred above the bar's
      place.
    * **The track menu**: a centred glass modal of three `GlassMenu.menu_list`
      columns, Audio, Subtitles and Picture (Fit, or Fill width for a file
      with black bars in its frame: `Command` `{:fill_width, _}`). Each
      column opens on **Default** — marked while the setting follows the
      title's default, with what that plays now — which puts the setting
      back on its default (`{:default, _}`); a choice is marked only while
      it overrides the default. the active entries marked, *None* first
      in Subtitles, bitmap tracks disabled with "Not on this TV" and a note
      when a file has nothing else (`viewing_track`, `viewing_menu_close`).

  The touch contract (a phone running the TV app): `Hooks.ViewingTouch`
  on the OSD turns a tap on the picture into `viewing_tap` (show the bar,
  or hide it while playing) and makes the seek bar a touch slider — press,
  drag with the thumb and the time following, release for one absolute
  seek (a press and release with no move is the tap). While a finger holds
  the bar the hook's scrub (`#viewing-scrub`, an ignored container in the
  bar) is the thumb: CSS hides the server's fill and handle and keeps the
  bar up, so the 1 Hz tick never moves the thumb under the finger. With
  the bar up, a coarse pointer gets the touch deck; a tap outside the open
  track menu closes it.

  The input contract: the layer root carries `data-viewing` (the page's
  behaviour wraps itself while it is present); the OSD is the active
  overlay (`data-detail-mode="modal"`, BACK pushes `viewing_back`); the
  menu, rendered before it in DOM order, is the active overlay while open
  (`data-nav-overlay="viewing_menu"`, BACK pushes `viewing_menu_close`) and
  is nested in the OSD's (`data-detail-nested`): closing it returns the
  cursor to the OSD rather than ending the page's overlay state.
  Nothing here animates continuously: the seek handle moves with the
  session's 1 Hz tick (measured on the Sony: a 60 fps page animation over
  4K video janks, a 1 Hz bar costs nothing).
  """

  use Phoenix.Component

  import MediaCentaurWeb.CoreComponents, only: [button: 1, icon: 1]

  alias MediaCentaur.Format
  alias MediaCentaur.Iso639
  alias MediaCentaur.Playback.{TrackResolver.Track, Viewing}
  alias MediaCentaurWeb.Components.GlassMenu

  @codec_labels %{
    "dts" => "DTS",
    "ac3" => "AC3",
    "eac3" => "E-AC3",
    "truehd" => "TrueHD",
    "aac" => "AAC",
    "opus" => "Opus",
    "flac" => "FLAC",
    "mp3" => "MP3",
    "pcm_s16le" => "PCM",
    "pcm_s24le" => "PCM",
    "subrip" => "SRT",
    "ass" => "ASS",
    "ssa" => "SSA",
    "webvtt" => "VTT",
    "mov_text" => "Text",
    "hdmv_pgs_subtitle" => "PGS",
    "dvd_subtitle" => "VobSub",
    "dvb_subtitle" => "DVB"
  }

  attr :viewing, Viewing, required: true, doc: "the player's viewing"

  attr :bar_shown?, :boolean,
    default: false,
    doc: "whether the bar is on screen (paused, or a key was pressed)"

  attr :menu_open?, :boolean, default: false, doc: "whether the track menu is open"

  @doc "The whole layer for one viewing: the track menu, then the OSD over the video."
  def viewing_layer(assigns) do
    ~H"""
    <div id="viewing" class="viewing" data-viewing>
      <.viewing_track_menu viewing={@viewing} open?={@menu_open?} />
      <div
        id="viewing-osd"
        class="viewing-osd"
        data-detail-mode="modal"
        data-dismiss-event="viewing_back"
        data-bar={if @bar_shown?, do: "shown", else: "hidden"}
        phx-hook="ViewingTouch"
      >
        <div :if={@viewing.state == :paused} class="viewing-centre" aria-hidden="true">
          <.icon name="hero-pause-solid" class="size-10" />
        </div>
        <.viewing_touch_deck :if={@bar_shown?} state={@viewing.state} />
        <.viewing_prompt :if={@viewing.prompt} prompt={@viewing.prompt} />
        <.viewing_subtitle
          :if={@viewing.subtitle_text}
          text={@viewing.subtitle_text}
          lifted={@bar_shown?}
        />
        <.viewing_bar viewing={@viewing} />
      </div>
    </div>
    """
  end

  attr :state, :atom, required: true, doc: "the viewing's state: `:playing` or `:paused`"

  @doc """
  The touch deck: a finger's controls, with the bar, drawn by CSS on a coarse
  pointer only (a remote's keys already do all of this). Back at the top
  left pushes `viewing_back` — the door a remote's BACK takes — the track
  menu's button at the top right pushes `viewing_menu_open`, a remote's
  MENU, whether the film plays or is paused (beneath the prompt while one
  shows), and, in the centre, ten seconds back, play/pause and ten seconds
  forward push the commands a remote's keys push
  (`campaigns/adaptive-layout.md`, M3).
  """
  def viewing_touch_deck(assigns) do
    ~H"""
    <div class="viewing-touch">
      <.button
        id="viewing-touch-back"
        variant="neutral"
        shape="circle"
        size="lg"
        class="viewing-touch-back"
        phx-click="viewing_back"
        aria-label="Back"
      >
        <.icon name="hero-arrow-left" class="size-6" />
      </.button>
      <.button
        id="viewing-touch-tracks"
        variant="neutral"
        shape="circle"
        size="lg"
        class="viewing-touch-tracks"
        phx-click="viewing_menu_open"
        aria-label="Audio, subtitles & picture"
      >
        <.icon name="hero-adjustments-horizontal" class="size-6" />
      </.button>
      <div class="viewing-touch-centre">
        <.button
          id="viewing-touch-skip-back"
          variant="neutral"
          shape="circle"
          size="lg"
          class="viewing-touch-skip"
          phx-click="viewing_command"
          phx-value-command="seek"
          phx-value-seconds="-10"
          aria-label="Back 10 seconds"
        >
          <.icon name="hero-arrow-uturn-left" class="size-5" />
          <span class="viewing-touch-skip-seconds">10</span>
        </.button>
        <.button
          id="viewing-touch-pause"
          variant="neutral"
          shape="circle"
          size="lg"
          class="viewing-touch-pause"
          phx-click="viewing_command"
          phx-value-command="toggle_pause"
          aria-label={if @state == :paused, do: "Play", else: "Pause"}
        >
          <.icon
            name={if @state == :paused, do: "hero-play-solid", else: "hero-pause-solid"}
            class="size-8"
          />
        </.button>
        <.button
          id="viewing-touch-skip-forward"
          variant="neutral"
          shape="circle"
          size="lg"
          class="viewing-touch-skip"
          phx-click="viewing_command"
          phx-value-command="seek"
          phx-value-seconds="10"
          aria-label="Forward 10 seconds"
        >
          <.icon name="hero-arrow-uturn-right" class="size-5" />
          <span class="viewing-touch-skip-seconds">10</span>
        </.button>
      </div>
    </div>
    """
  end

  attr :viewing, Viewing, required: true

  @doc "The bar: scrim, title, episode line, the clock at both ends of the seek bar with chapter ticks."
  def viewing_bar(assigns) do
    assigns =
      assign(assigns,
        percent: percent(assigns.viewing.position_seconds, assigns.viewing.duration_seconds),
        ticks: ticks(assigns.viewing.chapters, assigns.viewing.duration_seconds),
        episode_line: episode_line(assigns.viewing)
      )

    ~H"""
    <div class="viewing-scrim" aria-hidden="true"></div>
    <div class="viewing-bar" data-component="viewing-bar">
      <div :if={@viewing.state == :paused} class="viewing-state">Paused</div>
      <div class="viewing-title text-on-image">{@viewing.entity_name}</div>
      <div :if={@episode_line} class="viewing-episode text-on-image">{@episode_line}</div>
      <div class="viewing-row">
        <span class="viewing-clock">{Format.format_seconds(@viewing.position_seconds)}</span>
        <div
          class="viewing-seek"
          data-viewing-seek
          data-duration={@viewing.duration_seconds}
          role="progressbar"
          aria-valuenow={@percent}
          aria-valuemin="0"
          aria-valuemax="100"
        >
          <%!-- The scrub: the hook's thumb while a finger holds the bar
                (`Hooks.ViewingTouch`). Rendered once and never patched, so
                the hook's state on its children outlives the 1 Hz tick. --%>
          <b id="viewing-scrub" class="viewing-scrub" phx-update="ignore" aria-hidden="true">
            <span class="viewing-scrub-state">
              <i class="viewing-scrub-fill"></i>
              <b class="viewing-scrub-thumb"><span class="viewing-scrub-time"></span></b>
            </span>
          </b>
          <span :for={tick <- @ticks} class="viewing-tick" style={"left: #{tick}%"}></span>
          <i
            class={["viewing-fill", @viewing.state == :paused && "viewing-fill--paused"]}
            style={"width: #{@percent}%"}
          ></i>
          <b class="viewing-handle" style={"left: #{@percent}%"}></b>
        </div>
        <span class="viewing-clock">{Format.format_seconds(@viewing.duration_seconds)}</span>
      </div>
      <%!-- The track menu without a Menu key, which most Google TV remotes
            lack: DOWN reaches it while paused (`viewing_behavior.js`). Not a
            nav item — one would take the cursor as the pause renders it, and
            the next OK would open the menu instead of resuming. Not drawn on
            a coarse pointer, whose touch deck has the menu's button. --%>
      <div :if={@viewing.state == :paused} class="viewing-actions">
        <.button
          id="viewing-tracks"
          variant="secondary"
          size="lg"
          phx-click="viewing_menu_open"
          data-viewing-tracks
          tabindex="0"
        >
          <.icon name="hero-language" class="size-4" /> Audio, subtitles &amp; picture
        </.button>
      </div>
    </div>
    """
  end

  attr :prompt, :any,
    required: true,
    doc: "`Viewing.prompt/0`: Skip Intro, Next Episode or the countdown"

  @doc "The prompt pill at the top right: the layer's one nav item, with its key hint."
  def viewing_prompt(assigns) do
    ~H"""
    <.button
      id="viewing-prompt"
      variant="primary"
      size="lg"
      class="viewing-prompt"
      phx-click="viewing_prompt"
      data-nav-item
      data-viewing-prompt
      tabindex="0"
    >
      <kbd class="viewing-key">OK</kbd>
      {prompt_label(@prompt)}
      <.icon name="hero-forward-solid" class="size-5" />
    </.button>
    """
  end

  attr :text, :string, required: true
  attr :lifted, :boolean, default: false, doc: "above the bar while the bar shows"

  @doc "The current subtitle line, plain text over the picture."
  def viewing_subtitle(assigns) do
    ~H"""
    <div class={["viewing-subtitle text-on-image", @lifted && "viewing-subtitle--lifted"]}>
      <span :for={line <- String.split(@text, "\n")} class="block">{line}</span>
    </div>
    """
  end

  attr :viewing, Viewing, required: true
  attr :open?, :boolean, default: false

  @doc "The track menu: Audio, Subtitles and Picture as three menu lists in a centred glass modal; bitmap tracks disabled."
  def viewing_track_menu(assigns) do
    assigns = assign(assigns, bitmap_only?: bitmap_only?(assigns.viewing.subtitle_tracks))

    ~H"""
    <div
      id="viewing-menu"
      class="viewing-menu-backdrop"
      data-state={if @open?, do: "open", else: "closed"}
      data-detail-mode={@open? && "modal"}
      data-detail-nested="true"
      data-dismiss-event="viewing_menu_close"
      data-nav-overlay="viewing_menu"
    >
      <div class="viewing-menu glass-surface" phx-click-away={@open? && "viewing_menu_close"}>
        <h2 class="viewing-menu-title">Audio, subtitles &amp; picture</h2>
        <div class="viewing-menu-columns">
          <div class="viewing-menu-column">
            <h3 class="viewing-menu-heading">Audio</h3>
            <GlassMenu.menu_list
              id="viewing-audio"
              zone="viewing_audio"
              class="viewing-menu-list"
            >
              <:item
                id="viewing-audio-default"
                event="viewing_track"
                values={%{"kind" => "audio", "id" => "default"}}
                active={@viewing.follows_default.audio}
              >
                <span class="viewing-menu-label">Default</span>
                <span :if={@viewing.follows_default.audio} class="viewing-menu-meta">
                  {playing_label(@viewing.audio_tracks, @viewing.aid)}
                </span>
              </:item>
              <:item
                :for={track <- @viewing.audio_tracks}
                id={"viewing-audio-#{track.index}"}
                event="viewing_track"
                values={%{"kind" => "audio", "id" => to_string(track.index)}}
                active={not @viewing.follows_default.audio and track.index == @viewing.aid}
              >
                <span class="viewing-menu-label">{track_label(track)}</span>
                <span class="viewing-menu-meta">{codec_label(track)}</span>
              </:item>
            </GlassMenu.menu_list>
          </div>
          <div class="viewing-menu-column">
            <h3 class="viewing-menu-heading">Subtitles</h3>
            <GlassMenu.menu_list
              id="viewing-subtitles"
              zone="viewing_subtitles"
              class="viewing-menu-list"
            >
              <:item
                id="viewing-subtitles-default"
                event="viewing_track"
                values={%{"kind" => "subtitle", "id" => "default"}}
                active={@viewing.follows_default.subtitles}
              >
                <span class="viewing-menu-label">Default</span>
                <span :if={@viewing.follows_default.subtitles} class="viewing-menu-meta">
                  {if subtitles_off?(@viewing.sid),
                    do: "None",
                    else: playing_label(@viewing.subtitle_tracks, @viewing.sid)}
                </span>
              </:item>
              <:item
                id="viewing-subtitles-none"
                event="viewing_track"
                values={%{"kind" => "subtitle", "id" => "none"}}
                active={not @viewing.follows_default.subtitles and subtitles_off?(@viewing.sid)}
              >
                <span class="viewing-menu-label">None</span>
              </:item>
              <:item
                :for={track <- @viewing.subtitle_tracks}
                id={"viewing-subtitles-#{track.index}"}
                event="viewing_track"
                values={%{"kind" => "subtitle", "id" => to_string(track.index)}}
                active={not @viewing.follows_default.subtitles and track.index == @viewing.sid}
                disabled={Viewing.bitmap_track?(track)}
              >
                <span class="viewing-menu-label">{track_label(track)}</span>
                <span class="viewing-menu-meta">
                  {if Viewing.bitmap_track?(track), do: "Not on this TV", else: codec_label(track)}
                </span>
              </:item>
            </GlassMenu.menu_list>
          </div>
          <div class="viewing-menu-column">
            <h3 class="viewing-menu-heading">Picture</h3>
            <GlassMenu.menu_list
              id="viewing-picture"
              zone="viewing_picture"
              class="viewing-menu-list"
            >
              <:item
                id="viewing-picture-default"
                event="viewing_picture"
                values={%{"fill" => "default"}}
                active={@viewing.follows_default.picture}
              >
                <span class="viewing-menu-label">Default</span>
                <span :if={@viewing.follows_default.picture} class="viewing-menu-meta">Fit</span>
              </:item>
              <:item
                id="viewing-picture-fit"
                event="viewing_picture"
                values={%{"fill" => "fit"}}
                active={not @viewing.follows_default.picture and not @viewing.fill_width}
              >
                <span class="viewing-menu-label">Fit</span>
              </:item>
              <:item
                id="viewing-picture-width"
                event="viewing_picture"
                values={%{"fill" => "width"}}
                active={not @viewing.follows_default.picture and @viewing.fill_width}
              >
                <span class="viewing-menu-label">Fill width</span>
              </:item>
            </GlassMenu.menu_list>
          </div>
        </div>
        <p :if={@bitmap_only?} class="viewing-menu-note">
          This file's subtitles are images (PGS), which the TV player cannot draw. Text subtitles would show here.
        </p>
        <div class="viewing-menu-hint">
          <kbd class="viewing-key">◀ ▶</kbd>
          column <kbd class="viewing-key">▲ ▼</kbd>
          choose <kbd class="viewing-key">OK</kbd>
          apply <kbd class="viewing-key">BACK</kbd> close
        </div>
      </div>
    </div>
    """
  end

  # --- labels ---

  @doc false
  def prompt_label({:skip_intro, _target}), do: "Skip Intro"
  def prompt_label(:next_episode), do: "Next Episode"
  def prompt_label({:next_episode_in, seconds}), do: "Next episode in #{seconds} s"

  defp episode_line(
         %Viewing{season_number: season, episode_number: episode, episode_name: name} = viewing
       )
       when is_integer(season) and is_integer(episode) do
    Enum.join([Format.episode_range_label(season, episode, viewing.episode_count), name], " · ")
  end

  defp episode_line(%Viewing{episode_name: name}) when is_binary(name), do: name
  defp episode_line(_viewing), do: nil

  defp percent(position, duration) when is_number(duration) and duration > 0,
    do: Float.round(min(max(position / duration * 100, 0.0), 100.0), 2)

  defp percent(_position, _duration), do: 0

  defp ticks(chapters, duration) when is_list(chapters) and is_number(duration) and duration > 0 do
    chapters
    |> Enum.map(&(Map.get(&1, "time") || Map.get(&1, :time)))
    |> Enum.filter(&(is_number(&1) and &1 > 0 and &1 < duration))
    |> Enum.map(&Float.round(&1 / duration * 100, 2))
  end

  defp ticks(_chapters, _duration), do: []

  defp track_label(%Track{title: title}) when is_binary(title) and title != "", do: title

  defp track_label(%Track{lang: lang}) when is_binary(lang), do: Iso639.display_name(lang)

  defp track_label(%Track{index: index}), do: "Track #{index}"

  defp codec_label(%Track{codec: codec}),
    do: Map.get(@codec_labels, codec, codec && String.upcase(codec))

  defp subtitles_off?(sid), do: sid in [nil, false, "no"]

  # What a column's Default plays now: the selected track's label.
  defp playing_label(tracks, id) do
    case Enum.find(tracks, &(&1.index == id)) do
      nil -> nil
      track -> track_label(track)
    end
  end

  defp bitmap_only?([]), do: false
  defp bitmap_only?(tracks), do: Enum.all?(tracks, &Viewing.bitmap_track?/1)
end
