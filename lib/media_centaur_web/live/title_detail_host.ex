defmodule MediaCentaurWeb.Live.TitleDetailHost do
  @moduledoc """
  The host of the title detail modal (UIDR-043) — one trait for every
  LiveView that opens a title: it owns the URL, the open `Title.Detail`
  and `Title.ModalState`, every event of the modal, the owned asyncs,
  and the subscriptions that keep an open detail honest. Home, Library,
  Search, Social and Downloads `use` it.

  ## Host contract

  `use MediaCentaurWeb.Live.TitleDetailHost` registers an `on_mount`
  that declares the modal's topics through `Live.Subscriptions`, seeds
  `:title_detail`, `:modal_state`, `:title_opening`, `:title_playback`
  and `:finished_id`, and attaches four lifecycle hooks:

  | Hook | Does |
  |---|---|
  | `:handle_params` | opens, refreshes or closes the modal from `?title=<ref>` (`TitleRef`) with `view` and `activity`, or from `?entity=<uuid>` — canonicalised to the title address when the entity has a TMDB identity, else the residue |
  | `:handle_event` | every modal control, halting: `open_title`, `select_entity`, `close_title`, `select_detail_view`, `set_rung`, `caught_up` (and its two menu events), `reset_lower_quality`, `review_open`, `finish_prompt_done`, `download`, `download_mode_toggle`, `download_scope_toggle`, `download_menu_close`, `download_scope`, `download_grab_rest_toggle`, `activity_delete`, `refresh_from_tmdb`, the library sections' (`LibraryEvents.events/0`), and the toolbar's verbs on a title shown outside its detail — `title_list`, `title_download`, `title_ignore` by `ref` (with `activity` for a friend's provenance), `ignore_undo`, `ignore_undo_dismiss`; `:ignore_undo` is the host's assign, the page draws the toast |
  | `:handle_async` | the fetched open, the live preview, the manual plan, the missing-episode plan, the file-info load, the delete and the TMDB check — each landing by subject and dropped when the person moved on |
  | `:handle_info` | refreshes the open detail by identity on the topics below, then continues so the host's own clauses run |
  | `use ReviewFlow` | injects the Review modal's own controls; `review_open` opens it on the detail's title |

  A host that `use`s this module must not also `use` `EntityModal`: both
  inject `ReviewFlow`. Beyond the `use`, the host implements three
  callbacks (the third is shared with `Live.PlanHost`):

  * `page_facts/3` — what this page alone holds about a ref: an
    in-memory snapshot when it has one (an omnibox result, a plan's
    subject, a feed activity's title). `{nil, %{}}` when it knows
    nothing, which is never a reason not to open. Every other fact —
    the activity the modal speaks for included — is read by identity.
  * `overlay_path/2` — the page's own path with an overlay's query
    applied (`[]` closes every overlay), so leaving a modal never changes
    tab. The plan modal (`Live.PlanHost`, which every host of this trait
    also `use`s) addresses itself through the same builder; opening the
    picker swaps this modal for it.
  * `download_started/1` — where the page leaves the person once a
    download has started (`PlanFlow.land_started/3`, a plan approved):
    Downloads patches to its Activity tab, where the download shows up,
    dropping whichever modal was open; every other page closes this
    modal (`close_title/1`) — the sidebar's Downloads entry has already
    been pointed at Activity.

  and keeps `:today`, `:spoiler_free`, `:tmdb_ready`
  and `:features` assigns (the settings traits, the
  router's `CapabilitiesAware` and `FeaturesAware`), which the panel
  reads; Review is offered while `:social` is in the set, a film's
  Letterboxd ratings while `:letterboxd` is.

  ## Resolving a title

  The modal's subject is a TMDB identity, and the snapshot it opens from
  is resolved here by that identity, in order: the open detail's own; the
  title intent's embedded snapshot (`Watchlist.get_intent/2` — any title
  on the ladder, listed, ignored or tracked); the owner's entity when the
  library owns the title (`Logic.snapshot_from_entity/1`); the activity
  the modal was opened from; the page's in-memory copy; and TMDB itself,
  fetched asynchronously, for a deep link to a title nothing here holds.
  The facts — the library half (`LibraryHalf`), rung, acquisition state,
  artwork, the tracked-title half (`TrackingDetail`), the title's social
  activity for the social capsule, the activity the modal speaks for (`Activities.get_row/1`,
  from the `activity` param), the intent's note — are read from their
  owning contexts by the same identity: local reads, milliseconds
  (ADR-051). An open detail is never closed by the lists changing
  beneath it (`refresh_title_detail/1`); closing is an explicit act.

  ## Subscriptions

  Declared through the one door, so a page declaring the same topic for
  its own rows subscribes once:

  | Topic | Reaction |
  |---|---|
  | `library:updates`, `library:views`, `library:availability` | re-resolve the owner by ref (an import can make an open unowned title owned); reload the half |
  | `playback:events` | in-memory merges by container id; the playing set for delete protection; `SessionEnded` → the finish prompt (below) |
  | `release_tracking:updates`, `watchlist:updates`, `activities:updates`, `acquisition:updates` | rebuild the detail's facts by identity |

  ## The finish prompt

  A `SessionEnded` naming a finished title opens its detail with the
  finish prompt (UIDR-052, decided by `Finish.reaction/4` under the
  `FinishPrompt` preference): a movie, standalone or in a collection, or
  a show whose latest aired episode the session completed — the one case
  that reads the series' TMDB record. In place when its detail is open on
  that subject, otherwise by patching `?entity=<id>`, which opens a
  collection on the finished member. `:finished_id` holds the library id,
  not `ModalState` — the state is replaced on every open, and the entity
  address canonicalises through a second patch. Done
  (`finish_prompt_done`), closing, and another title taking the modal
  clear it. The page passes it to `DetailPanel`, which draws the prompt
  while it is the open subject (`Detail.Logic.finish_prompt/3`).

  ## Setting a rung

  `set_rung` is the modal's one intent event: listing, following and
  stopping are one ladder (UIDR-042), written through
  `Acquisition.apply_rung/4`.
  """

  import Phoenix.Component, only: [assign: 2, assign: 3, update: 3]
  import Phoenix.LiveView
  import MediaCentaurWeb.LiveHelpers, only: [image_url: 2]

  alias MediaCentaur.Acquisition.{DownloadParams, PlanEvents, TitleStates}
  alias MediaCentaur.Acquisition.TitleDownloadParams
  alias MediaCentaur.Activities
  alias MediaCentaur.Capabilities
  alias MediaCentaur.Watchlist
  alias MediaCentaur.Watchlist.TitleIntent
  alias MediaCentaur.Library
  alias MediaCentaur.ReleaseTracking
  alias MediaCentaur.Settings.Preferences.FinishPrompt
  alias MediaCentaur.Settings.Preferences.PlanningMode
  alias MediaCentaur.Social.Person
  alias MediaCentaur.TMDB.ReleaseWindow
  alias MediaCentaur.TMDB.Store
  alias MediaCentaur.TMDB.Title
  alias MediaCentaur.TitleArtwork
  alias MediaCentaurWeb.Components.Detail.Logic, as: DetailLogic
  alias MediaCentaurWeb.Components.Detail.TitlePreview
  alias MediaCentaurWeb.Components.ReleaseTracking.TrackingDetail
  alias MediaCentaurWeb.Components.Title.Detail, as: TitleDetail
  alias MediaCentaurWeb.Components.Title.Logic
  alias MediaCentaurWeb.Components.Title.ModalState
  alias MediaCentaurWeb.SocialLive.ActivityWords
  alias MediaCentaurWeb.Live.PlanFlow
  alias MediaCentaurWeb.Live.ReviewFlow
  alias MediaCentaurWeb.LiveHelpers
  alias MediaCentaurWeb.Live.Subscriptions
  alias MediaCentaurWeb.Live.TitleDetailHost.Acquisition
  alias MediaCentaurWeb.Live.TitleDetailHost.Finish
  alias MediaCentaurWeb.Live.TitleDetailHost.LibraryEvents
  alias MediaCentaurWeb.Live.TitleDetailHost.TmdbEvents
  alias MediaCentaurWeb.Live.TitleDetailHost.LibraryHalf
  alias MediaCentaurWeb.Live.ViewingAware
  alias MediaCentaurWeb.TitleRef
  alias MediaCentaurWeb.ViewModel.Orientation
  alias MediaCentaurWeb.ViewModel.SeriesDetail

  import MediaCentaur.Acquisition.Pursuits.Events, only: [is_event: 1]

  require MediaCentaur.Log, as: Log

  @callback page_facts(socket :: Phoenix.LiveView.Socket.t(), TitleRef.ref(), params :: map()) ::
              {snapshot :: Title.t() | nil, facts :: map()}

  @callback overlay_path(socket :: Phoenix.LiveView.Socket.t(), query :: keyword()) ::
              String.t()

  @callback download_started(socket :: Phoenix.LiveView.Socket.t()) :: Phoenix.LiveView.Socket.t()

  @modal_events ~w(download_mode_toggle download_scope_toggle download_menu_close download_scope download_grab_rest_toggle download activity_delete review_open select_detail_view refresh_from_tmdb)
  @library_events LibraryEvents.events()
  @rungs ~w(off list follow grab ignored)

  @topics [
    Library,
    Library.Views,
    MediaCentaur.Playback,
    ReleaseTracking,
    Activities,
    MediaCentaur.Acquisition,
    Watchlist,
    Store
  ]

  defmacro __using__(_opts) do
    quote do
      @behaviour MediaCentaurWeb.Live.TitleDetailHost

      use MediaCentaurWeb.Live.ReviewFlow

      on_mount {MediaCentaurWeb.Live.TitleDetailHost, :default}
    end
  end

  def on_mount(:default, _params, _session, socket) do
    socket =
      @topics
      |> Enum.reduce(socket, &Subscriptions.subscribe(&2, &1))
      |> assign(
        title_detail: nil,
        modal_state: ModalState.new(),
        title_opening: nil,
        title_playback: LiveHelpers.load_playback_sessions(socket.assigns.player),
        finished_id: nil,
        ignore_undo: nil
      )
      |> ReviewFlow.init()
      |> attach_hook(:title_detail_params, :handle_params, &apply_title_params/3)
      |> attach_hook(:title_detail_events, :handle_event, &handle_title_event/3)
      |> attach_hook(:title_detail_async, :handle_async, &handle_title_async/3)
      |> attach_hook(:title_detail_pubsub, :handle_info, &handle_title_info/2)

    {:cont, socket}
  end

  # --- URL ---

  # `?title=<media_type>-<tmdb_id>` drives the modal: back closes, refresh
  # keeps it, the URL is shareable. `&view=` names the sub-view and
  # `&activity=<id>` the act a person card opened it from. `?entity=<uuid>`
  # is the residue's address and what an entity emitter hands the host:
  # it canonicalises to the title address when the entity has a TMDB
  # identity. A malformed or unknown param names nothing to open.
  def apply_title_params(%{"title" => param} = params, _uri, socket) do
    case TitleRef.parse(param) do
      {:ok, ref} -> {:cont, open_title(socket, ref, params)}
      :error -> {:cont, close(socket)}
    end
  end

  def apply_title_params(%{"entity" => id} = params, _uri, socket),
    do: {:cont, open_entity(socket, id, params)}

  def apply_title_params(_params, _uri, socket), do: {:cont, close(socket)}

  defp open_title(socket, ref, params) do
    {page_snapshot, facts} = socket.view.page_facts(socket, ref, params)
    library = LibraryHalf.load(socket.assigns.profile.id, ref)
    activity = activity_for(ref, params)
    facts = Map.merge(facts, %{library: library, activity: activity})

    case snapshot(socket, ref, library, activity, page_snapshot) do
      %Title{} = title -> open_from_snapshot(socket, ref, title, facts, params)
      nil -> open_from_tmdb(socket, ref)
    end
  end

  defp open_entity(socket, id, params) do
    case LibraryHalf.load_entity(socket.assigns.profile.id, id) do
      nil ->
        abandon_open(socket, "That title is no longer in the library.")

      library ->
        case Library.EntityView.title_ref(library.subject) do
          {_tmdb_id, _media_type} = ref -> canonicalise(socket, ref, library, params)
          nil -> open_residue(socket, id, library, params)
        end
    end
  end

  # A re-patch of the open residue keeps its files and may change the
  # view; another entity takes the modal.
  defp open_residue(
         %{assigns: %{title_detail: %TitleDetail{ref: nil} = open}} = socket,
         id,
         library,
         params
       ) do
    if LibraryHalf.subject(open) == {:entity, id} do
      detail = build_residue(socket, LibraryHalf.keep_files(library, open.library))

      socket
      |> assign(:title_detail, detail)
      |> update(:modal_state, &%{&1 | view: resolve_view(detail, params["view"])})
    else
      open_from_detail(socket, {:entity, id}, build_residue(socket, library), params)
    end
  end

  defp open_residue(socket, id, library, params),
    do: open_from_detail(socket, {:entity, id}, build_residue(socket, library), params)

  # A titled entity opens on its title address. The patch needs a live
  # socket; the dead render opens the title in place from the half it
  # already holds, and the join's params patch the URL.
  defp canonicalise(socket, ref, library, params) do
    if connected?(socket) do
      push_patch(socket, to: path(socket, [title: TitleRef.param(ref)] ++ view_query(params)))
    else
      title = snapshot(socket, ref, library, nil, nil)
      open_from_snapshot(socket, ref, title, %{library: library, activity: nil}, params)
    end
  end

  # The snapshot a ref opens from, by identity: the open detail's own,
  # then the TMDB store's (any title the app holds a reference to), then
  # the owner's entity, then the activity's embedded title, then the
  # page's in-memory copy. Nil leaves TMDB as the one source.
  defp snapshot(
         %{assigns: %{title_detail: %TitleDetail{ref: ref, title: title}}},
         ref,
         _library,
         _activity,
         _page_snapshot
       ), do: title

  defp snapshot(_socket, ref, library, activity, page_snapshot) do
    Store.snapshot(ref) || entity_snapshot(library) || activity_snapshot(activity) || page_snapshot
  end

  defp entity_snapshot(%{subject: subject}), do: Logic.snapshot_from_entity(subject)
  defp entity_snapshot(nil), do: nil

  defp activity_snapshot(%{activity: %{title: %Title{} = title}}), do: title
  defp activity_snapshot(_none), do: nil

  # The activity the modal speaks for, by identity — and only for the
  # open title: a link naming another title's activity says nothing.
  defp activity_for(ref, %{"activity" => id}) when is_binary(id) do
    case Activities.get_row(id) do
      %{activity: %{tmdb_id: tmdb_id, media_type: media_type}} = row when {tmdb_id, media_type} == ref ->
        row

      _other ->
        nil
    end
  end

  defp activity_for(_ref, _params), do: nil

  defp activity_params(%TitleDetail{activity: %{activity: %{id: id}}}), do: %{"activity" => id}
  defp activity_params(_detail), do: %{}

  # A re-patch of the open title keeps its preview and its files and may
  # change the view; another title takes the modal.
  defp open_from_snapshot(
         %{assigns: %{title_detail: %TitleDetail{ref: ref} = open}} = socket,
         ref,
         title,
         facts,
         params
       ) do
    facts = Map.update!(facts, :library, &LibraryHalf.keep_files(&1, open.library))
    detail = build_detail(socket, title, facts, open.preview)

    socket
    |> assign(:title_detail, detail)
    |> update(:modal_state, &%{&1 | view: resolve_view(detail, params["view"])})
  end

  defp open_from_snapshot(socket, ref, title, facts, params) do
    detail = build_detail(socket, title, facts, nil)
    socket |> open_from_detail({:title, ref}, detail, params) |> fetch_preview(title)
  end

  # Another title takes the modal: whatever was open or opening is
  # dropped, the per-opening state starts fresh (the series' oriented
  # season expanded), and the owned title's files start loading.
  # A switch to another member of the open collection is the same
  # document (UIDR-023): the state stays, the view follows the params.
  defp open_from_detail(socket, subject, detail, params) do
    view = resolve_view(detail, params["view"])

    if same_document?(socket.assigns.title_detail, detail) do
      library = LibraryHalf.keep_files(detail.library, socket.assigns.title_detail.library)

      socket
      |> cancel_opening()
      |> assign(:title_detail, %{detail | library: library})
      |> update(:modal_state, &%{&1 | view: view})
    else
      socket
      |> reset_detail()
      |> assign(:title_detail, detail)
      |> assign(:modal_state, ModalState.new(view, initial_expanded_seasons(detail)))
      |> keep_finish_for(detail)
      |> start_files_load(subject, detail)
    end
  end

  defp same_document?(%TitleDetail{library: %{}} = open, %TitleDetail{library: %{}} = next),
    do: LibraryHalf.container_id(open) == LibraryHalf.container_id(next)

  defp same_document?(_open, _next), do: false

  defp start_files_load(socket, subject, %TitleDetail{library: %{}} = detail),
    do: LibraryHalf.start_files_load(socket, subject, LibraryHalf.container_id(detail))

  defp start_files_load(socket, _subject, _unowned), do: socket

  # A fetch already under way for the ref is left to land. Otherwise the
  # fetch starts, once connected — the dead render has no process for it
  # to answer to. What stands in the way (no TMDB key, no such title, TMDB
  # not answering) is the fetch's result: flashed, and the param dropped,
  # by the one result handler.
  defp open_from_tmdb(%{assigns: %{title_opening: ref}} = socket, ref), do: socket

  defp open_from_tmdb(socket, ref) do
    socket = reset_detail(socket)

    if connected?(socket) do
      socket
      |> assign(:title_opening, ref)
      |> start_async({:title_open, ref}, fn -> fetch_title(ref) end)
    else
      socket
    end
  end

  defp reset_detail(socket) do
    socket
    |> cancel_opening()
    |> assign(title_detail: nil, modal_state: ModalState.new())
  end

  # Closing also abandons a manual plan being created: the person left, so
  # nobody should be taken to its board.
  defp close(socket) do
    socket
    |> cancel_pending_download()
    |> reset_detail()
    |> assign(:finished_id, nil)
  end

  # The finish prompt belongs to the finished entity: another title taking
  # the modal drops it.
  defp keep_finish_for(socket, detail) do
    if DetailLogic.subject_id(detail) == socket.assigns.finished_id,
      do: socket,
      else: assign(socket, :finished_id, nil)
  end

  defp cancel_opening(%{assigns: %{title_opening: nil}} = socket), do: socket

  defp cancel_opening(%{assigns: %{title_opening: ref}} = socket),
    do: socket |> cancel_async({:title_open, ref}) |> assign(:title_opening, nil)

  defp cancel_pending_download(
         %{assigns: %{title_detail: %TitleDetail{ref: ref}, modal_state: state}} = socket
       ) do
    case state.pending do
      {:download, name} -> cancel_async(socket, {:title_download, ref, name})
      _none -> socket
    end
  end

  defp cancel_pending_download(socket), do: socket

  # The view a `?view=` value resolves to for the open detail: only the
  # views the subject has, and only an owned title has any.
  defp resolve_view(%TitleDetail{library: nil}, _requested), do: :main

  defp resolve_view(%TitleDetail{library: library}, requested),
    do: DetailLogic.resolve_view(DetailLogic.controls_entity(library), parse_view(requested))

  defp parse_view("info"), do: :info
  defp parse_view("cast"), do: :cast
  defp parse_view(_main), do: :main

  # The season holding the next episode opens expanded, from the same
  # `Orientation` the hero hairline reads, so the two cannot disagree.
  defp initial_expanded_seasons(%TitleDetail{
         library: %{entry: %SeriesDetail{seasons: seasons, title_progress: title_progress}}
       }) do
    seasons |> Orientation.for_series(title_progress) |> Orientation.initial_expanded_seasons()
  end

  defp initial_expanded_seasons(_detail), do: MapSet.new()

  @doc """
  Rebuilds the open detail from current facts (a rung moved, a plan
  landed, a friend's act arrived, an import made the title owned). An
  open detail is never closed by a refresh: it keeps its own snapshot,
  its files and its preview, and re-reads the facts the contexts hold by
  identity — so when the bookmark takes the title off the list, or Off
  deletes the tracked title, the control that removed it is still there
  to undo it. Closing is an explicit act. The residue re-reads its
  entity, and closes only when the entity is gone. A no-op while closed.
  """
  @spec refresh_title_detail(Phoenix.LiveView.Socket.t()) :: Phoenix.LiveView.Socket.t()
  def refresh_title_detail(%{assigns: %{title_detail: nil}} = socket), do: socket

  def refresh_title_detail(
        %{assigns: %{title_detail: %TitleDetail{ref: nil, library: library}}} = socket
      ) do
    case LibraryHalf.reload(socket.assigns.profile.id, library) do
      nil -> close_title(socket)
      reloaded -> assign(socket, :title_detail, build_residue(socket, reloaded))
    end
  end

  def refresh_title_detail(%{assigns: %{title_detail: %TitleDetail{} = detail}} = socket) do
    params = activity_params(detail)
    {_page_snapshot, facts} = socket.view.page_facts(socket, detail.ref, params)

    library =
      socket.assigns.profile.id |> LibraryHalf.load(detail.ref) |> LibraryHalf.keep_files(detail.library)

    facts = Map.merge(facts, %{library: library, activity: activity_for(detail.ref, params)})
    refreshed = build_detail(socket, detail.title, facts, detail.preview)
    socket = socket |> assign(:title_detail, refreshed) |> leave_lost_view(refreshed)

    # An import landed while the title was open: the files start loading.
    if is_nil(detail.library) and library,
      do: start_files_load(socket, {:title, detail.ref}, refreshed),
      else: socket
  end

  # The view is the URL's (`?view=`), and only `handle_params` writes it.
  # A subject that no longer has the one showing — its last files went
  # while Manage was up, so it is unowned now — is patched to its own
  # address, where `handle_params` resolves its root view. Left alone,
  # BACK would be answered as a return from a sub-view the page no longer
  # shows, and the modal would stay up.
  defp leave_lost_view(%{assigns: %{modal_state: %ModalState{view: view}}} = socket, detail) do
    if resolve_view(detail, Atom.to_string(view)) == view,
      do: socket,
      else: push_patch(socket, to: path(socket, address_query(detail)))
  end

  # The facts, from the contexts that own them, by identity. The library
  # half and the activity arrive in `given` when the caller has already
  # read them; the rest is read here. An owned title dresses itself from
  # the library's images; an unowned one from the artwork cache and the
  # snapshot's paths.
  defp build_detail(socket, %Title{} = title, given, preview) do
    ref = Title.ref(title)
    library = Map.get_lazy(given, :library, fn -> LibraryHalf.load(socket.assigns.profile.id, ref) end)
    artwork = TitleArtwork.urls(title, library_images(library), :w92)
    downloads? = downloads?(socket)
    acquisition? = downloads? and Capabilities.acquisition_ready?()
    planning_mode = PlanningMode.value()
    today = socket.assigns.today

    facts = %{
      library: library,
      activity: Map.get(given, :activity),
      rung: Watchlist.rung(title.tmdb_id, title.media_type),
      lower_quality_accepted?:
        DownloadParams.lower_quality_accepted?(TitleDownloadParams.get(title.tmdb_id, title.media_type)),
      acquisition_state: Map.get(TitleStates.for_refs([ref]), ref),
      release_mode_available: downloads? and Capabilities.prowlarr_ready?(),
      poster_url: artwork.poster_url,
      backdrop_url: artwork.backdrop_url,
      logo_url: artwork.logo_url,
      tracking:
        TrackingDetail.load(ref, %{
          today: today,
          acquisition_ready?: acquisition?,
          approval_policy: PlanningMode.approval_policy(planning_mode)
        }),
      acquisition?: acquisition?,
      downloads?: downloads?,
      release_window: nil,
      planning_mode: planning_mode,
      social_activity: Map.get(Activities.activity_for([ref]), ref, []),
      intent_note: intent_note(ref),
      preview: preview
    }

    Logic.title_detail(title, Map.merge(facts, stored_facts(ref)))
  end

  # The pair the card's selects name, `:latest` from the button alone; nil
  # for a malformed click.
  defp caught_up_target(%{"season" => season, "episode" => episode}) do
    with {season, ""} when season >= 1 <- Integer.parse(to_string(season)),
         {episode, ""} when episode >= 1 <- Integer.parse(to_string(episode)) do
      {season, episode}
    else
      _malformed -> nil
    end
  end

  defp caught_up_target(_params), do: :latest

  # The series' latest aired episode, from its TMDB record — nil without
  # a TMDB identity or a record.
  defp latest_aired_episode(series_id) do
    with [{_id, tmdb_id}] <- Library.ExternalIds.tmdb_ids_for_tv_series([series_id]),
         %{payload: payload} <- Store.get({tmdb_id, :tv_series}) do
      ReleaseTracking.Calendar.latest_aired(payload)
    else
      _ -> nil
    end
  end

  # Settled in the TMDB store (ADR-071): no release fact can change. A
  # title the store has never held is not.
  # The facts the stored TMDB record carries, in one read: whether it is
  # settled, and a series' count of regular seasons. A title the store
  # does not hold yet has neither; the preview's landing reads them again
  # once its fetch has stored the record.
  defp stored_facts(ref) do
    case Store.get(ref) do
      %{settled_at: settled_at, payload: payload} ->
        %{settled?: match?(%DateTime{}, settled_at), number_of_seasons: payload["number_of_seasons"]}

      nil ->
        %{settled?: false, number_of_seasons: nil}
    end
  end

  # The residue: an owned entity with no TMDB identity has the library
  # half as its one fact.
  # Whether the downloads feature is on (ADR-081): off, a title
  # has no Download control and Auto-grab is not offered.
  defp downloads?(socket), do: :acquisition in socket.assigns.features

  defp build_residue(socket, library) do
    Logic.title_detail(nil, %{
      library: library,
      rung: nil,
      acquisition_state: nil,
      release_mode_available: false,
      acquisition?: downloads?(socket) and Capabilities.acquisition_ready?(),
      downloads?: downloads?(socket),
      planning_mode: PlanningMode.value()
    })
  end

  # The library's image ladder (UIDR-021): the subject's art, then the
  # container's — a collection member rarely carries its own backdrop.
  # The library tier of the ladder, from the one loaded entity: the
  # subject's image, else its entry's. `TitleArtwork` takes it from here.
  defp library_images(library), do: Map.new(~w(poster backdrop logo), &{&1, library_image(library, &1)})

  defp library_image(nil, _role), do: nil

  defp library_image(%{subject: subject, entry: %{entity: entity}}, role),
    do: image_url(subject, role) || image_url(entity, role)

  # The person's own words on the record, or the review text copied in as
  # provenance when the title was listed from a friend's review.
  defp intent_note({tmdb_id, media_type}) do
    case Watchlist.get_intent(tmdb_id, media_type) do
      %TitleIntent{note: note} -> note
      nil -> nil
    end
  end

  # The live preview runs as an owned async (cancelled with the view,
  # awaitable in tests); the modal reads the snapshot until it lands.
  # An owned title has no preview: its entity is the richer source.
  # Without a working TMDB key the snapshot is all there is.
  defp fetch_preview(socket, %Title{} = title) do
    if Capabilities.tmdb_ready?() and is_nil(socket.assigns.title_detail.library) do
      ref = Title.ref(title)
      today = socket.assigns.today
      start_async(socket, {:title_preview, ref}, fn -> load_preview(title, today) end)
    else
      socket
    end
  end

  defp load_preview(%Title{} = title, today) do
    with {:ok, payload} <- fetch_payload(Title.ref(title)),
         do: {:ok, preview_from_payload(title, payload, today)}
  end

  # A deep link to a title no row knows: the detail payload is both the
  # snapshot the modal opens from and the preview that dresses it, so one
  # fetch serves both. TMDB's 404 is "no such title"; a payload without an
  # identity or a name is reported the same way.
  defp fetch_title({_tmdb_id, media_type} = ref) do
    with :ok <- tmdb_ready(),
         {:ok, payload} <- fetch_payload(ref),
         {:ok, %Title{} = title} <- Title.from_tmdb(payload, media_type) do
      {:ok, {title, payload}}
    else
      {:error, {:http_error, 404, _body}} -> {:error, :not_found}
      {:error, %Ecto.Changeset{}} -> {:error, :not_found}
      {:error, reason} -> {:error, reason}
    end
  end

  defp tmdb_ready, do: if(Capabilities.tmdb_ready?(), do: :ok, else: {:error, :tmdb_not_ready})

  # The stored title (ADR-071): a request only for a title the store has
  # never held. TMDB's 404 surfaces from that first contact as before.
  defp fetch_payload(ref) do
    with {:ok, %{payload: payload}} <- Store.ensure(ref), do: {:ok, payload}
  end

  # The movie payload also says where the film stands in its release
  # sequence — the fact that decides whether there is a release to track.
  defp preview_from_payload(%Title{media_type: :movie}, movie, today),
    do: {TitlePreview.movie(movie, false), ReleaseWindow.from_payload(movie, today)}

  defp preview_from_payload(%Title{media_type: :tv_series}, show, _today),
    do: {TitlePreview.tv(show, false), nil}

  # --- Asyncs ---

  # A result for a plan the person walked away from — the cancel's own
  # exit, or a reply already queued when the modal closed — is dropped.
  def handle_title_async({:title_download, _ref, name}, result, socket) do
    if Acquisition.pending?(socket, {:download, name}),
      do: {:halt, land_download(socket, name, result)},
      else: {:halt, socket}
  end

  # The fetched open. A result for a ref the person has moved on from — the
  # URL dropped it, or names another title — is dropped with it, the
  # cancel's own exit included.
  def handle_title_async({:title_open, ref}, _result, %{assigns: %{title_opening: opening}} = socket)
      when opening != ref, do: {:halt, socket}

  def handle_title_async({:title_open, ref}, {:ok, {:ok, {%Title{} = title, payload}}}, socket) do
    detail = build_detail(socket, title, %{}, nil)
    {preview, window} = preview_from_payload(title, payload, socket.assigns.today)
    detail = if detail.library, do: detail, else: %{detail | preview: preview, release_window: window}

    {:halt,
     socket
     |> assign(:title_opening, nil)
     |> open_from_detail({:title, ref}, detail, %{})}
  end

  def handle_title_async({:title_open, _ref}, {:ok, {:error, :tmdb_not_ready}}, socket),
    do: {:halt, socket |> assign(:title_opening, nil) |> abandon_open(tmdb_needed_flash())}

  def handle_title_async({:title_open, ref}, {:ok, {:error, :not_found}}, socket),
    do: {:halt, socket |> assign(:title_opening, nil) |> abandon_open(no_such_title_flash(ref))}

  def handle_title_async({:title_open, ref}, {:ok, {:error, reason}}, socket) do
    Log.warning(:tmdb, "could not open #{TitleRef.param(ref)} from TMDB — #{inspect(reason)}")
    {:halt, socket |> assign(:title_opening, nil) |> abandon_open(tmdb_unreachable_flash())}
  end

  def handle_title_async({:title_open, ref}, {:exit, reason}, socket) do
    Log.warning(:tmdb, "opening #{TitleRef.param(ref)} from TMDB crashed — #{inspect(reason)}")
    {:halt, socket |> assign(:title_opening, nil) |> abandon_open(tmdb_unreachable_flash())}
  end

  def handle_title_async(
        {:title_preview, ref},
        {:ok, {:ok, {%TitlePreview{} = preview, window}}},
        socket
      ) do
    case socket.assigns.title_detail do
      %TitleDetail{ref: ^ref, library: nil} = detail ->
        detail =
          struct!(detail, Map.merge(stored_facts(ref), %{preview: preview, release_window: window}))

        {:halt, assign(socket, :title_detail, detail)}

      _closed_owned_or_other ->
        {:halt, socket}
    end
  end

  def handle_title_async({:refresh_from_tmdb, _ref}, {:ok, result}, socket) do
    {level, message} = TmdbEvents.check_flash(result)

    {:halt,
     socket
     |> update(:modal_state, &%{&1 | tmdb_checking: false})
     |> put_flash(level, message)
     |> refresh_title_detail()}
  end

  def handle_title_async({:refresh_from_tmdb, ref}, {:exit, reason}, socket) do
    Log.warning(:tmdb, "refresh from TMDB crashed for #{TitleRef.param(ref)} — #{inspect(reason)}")
    {level, message} = TmdbEvents.check_flash({:error, reason})

    {:halt,
     socket
     |> update(:modal_state, &%{&1 | tmdb_checking: false})
     |> put_flash(level, message)}
  end

  def handle_title_async({:title_preview, _ref}, {:ok, {:error, reason}}, socket) do
    Log.debug(:tmdb, "title preview unavailable — #{inspect(reason)}")
    {:halt, socket}
  end

  def handle_title_async({:title_preview, _ref}, {:exit, reason}, socket) do
    Log.warning(:tmdb, "title preview crashed — #{inspect(reason)}")
    {:halt, socket}
  end

  def handle_title_async({:detail_files, subject}, result, socket),
    do: {:halt, LibraryHalf.apply_files(socket, subject, result)}

  def handle_title_async({:delete, subject}, {:ok, result}, socket),
    do: {:halt, LibraryEvents.apply_delete_result(socket, subject, result)}

  def handle_title_async({:delete, _subject}, {:exit, reason}, socket),
    do: {:halt, LibraryEvents.apply_delete_crash(socket, reason)}

  def handle_title_async({:missing_episode, _subject, unit}, result, socket) do
    if Acquisition.pending?(socket, {:missing_episode, unit}),
      do: {:halt, land_missing_episode(socket, result)},
      else: {:halt, socket}
  end

  def handle_title_async(_name, _result, socket), do: {:cont, socket}

  # Only a manual plan is made under the async, so its ending is manual's.
  defp land_download(socket, name, {:ok, {:ok, plan}}) do
    socket
    |> update(:modal_state, &%{&1 | open_menu: nil})
    |> Acquisition.pending(nil)
    |> PlanFlow.land_plan(:manually_select_release, plan, name, :leave)
  end

  defp land_download(socket, name, {:ok, {:error, reason}}) do
    Log.warning(:acquisition, "could not plan — #{name} — #{inspect(reason)}")
    socket |> Acquisition.pending(nil) |> put_flash(:error, PlanFlow.failure_flash(name, reason))
  end

  defp land_download(socket, name, {:exit, reason}) do
    Log.warning(:acquisition, "planning crashed — #{name} — #{inspect(reason)}")
    socket |> Acquisition.pending(nil) |> put_flash(:error, PlanFlow.failure_flash(name, :crashed))
  end

  defp land_missing_episode(socket, {:ok, result}),
    do: Acquisition.apply_missing_episode_result(socket, result)

  defp land_missing_episode(socket, {:exit, reason}),
    do: Acquisition.apply_missing_episode_crash(socket, reason)

  # --- PubSub ---

  def handle_title_info(message, socket), do: {:cont, react(message, socket)}

  # The playing set is kept while the modal is closed too: a delete
  # prompt must know about playback that started before the open. It is
  # the page's own player's: another device's viewing is not this page's.
  defp react({:playback_state_changed, event}, socket) do
    socket =
      update(
        socket,
        :title_playback,
        &LiveHelpers.apply_playback_change(&1, event, socket.assigns.player)
      )

    if viewing_takes_the_page?(event, socket), do: close_title(socket), else: socket
  end

  # UIDR-052: a finished title opens with the prompt — the modal may be
  # closed. `:stopped` arrived first (same session, same topic), so the
  # playing set no longer guards its delete. Only the profile that
  # watched is asked (ADR-078): another profile's session, or a page on
  # the pick path with no profile yet, leaves this page as it was.
  defp react(
         {:session_ended, %{profile_id: profile_id} = event},
         %{assigns: %{profile: %{id: profile_id}}} = socket
       ) do
    open_id = DetailLogic.subject_id(socket.assigns.title_detail)
    latest_aired = if Finish.episodes?(event), do: latest_aired_episode(event.entity_id)

    case Finish.reaction(event, open_id, FinishPrompt.enabled?(), latest_aired) do
      :ignore ->
        socket

      {:in_place, id} ->
        assign(socket, :finished_id, id)

      {:open, id} ->
        socket
        |> assign(:finished_id, id)
        |> push_patch(to: path(socket, entity: id))
    end
  end

  defp react({:session_ended, _another_profile}, socket), do: socket

  defp react(_message, %{assigns: %{title_detail: nil}} = socket), do: socket

  # The open detail holds one profile's progress and track memory; a
  # broadcast about another profile's is not merged into it.
  defp react({tag, %{profile_id: other}}, %{assigns: %{profile: %{id: mine}}} = socket)
       when tag in [:entity_progress_updated, :extra_progress_updated, :playback_override_changed] and
              other != mine, do: socket

  defp react({:entity_progress_updated, %{entity_id: id} = payload}, socket),
    do: merge_into_half(socket, id, &LibraryHalf.merge_progress(&1, payload))

  defp react({:extra_progress_updated, %{entity_id: id} = payload}, socket),
    do: merge_into_half(socket, id, &LibraryHalf.merge_extra_progress(&1, payload))

  defp react({:playback_override_changed, %{owner_type: type, owner_id: id}}, socket) do
    override = Library.PlaybackOverrides.get(socket.assigns.profile.id, type, id)
    merge_into_half(socket, id, &LibraryHalf.put_playback_override(&1, override))
  end

  # An import can make an open unowned title owned; a change to the owner
  # reloads its half.
  defp react({:entities_changed, %{entity_ids: ids}}, socket) do
    case LibraryHalf.container_id(socket.assigns.title_detail) do
      nil -> refresh_title_detail(socket)
      container_id -> if container_id in ids, do: refresh_title_detail(socket), else: socket
    end
  end

  # A drive mounting or unmounting arrives here too: the detail projection
  # patches `available?` in place on the availability event and announces
  # the change on `library:views`.
  defp react({:library_view_updated, :detail, _id}, socket), do: refresh_if_owned(socket)

  # The open title's stored record changed — a first contact landed, or a
  # check found something new: re-read the facts and the preview.
  defp react(
         {:tmdb_title_changed, ref},
         %{assigns: %{title_detail: %TitleDetail{ref: ref, title: %Title{} = title}}} = socket
       ), do: socket |> refresh_title_detail() |> fetch_preview(title)

  defp react({:tmdb_title_changed, _other_ref}, socket), do: socket

  defp react({tag, _payload}, socket)
       when tag in [
              :releases_updated,
              :item_removed,
              :title_intent_changed,
              :activity_received,
              :activity_sent,
              :activity_deleted
            ], do: refresh_title_detail(socket)

  defp react(%PlanEvents.Changed{}, socket), do: refresh_title_detail(socket)
  defp react(%struct{}, socket) when is_event(struct), do: refresh_title_detail(socket)
  defp react(_message, socket), do: socket

  defp refresh_if_owned(%{assigns: %{title_detail: %TitleDetail{library: nil}}} = socket), do: socket
  defp refresh_if_owned(socket), do: refresh_title_detail(socket)

  # A playback broadcast for the open container merges in memory; a
  # payload the merge cannot use asks for a reload.
  defp merge_into_half(socket, container_id, merge) do
    detail = socket.assigns.title_detail

    if LibraryHalf.container_id(detail) == container_id do
      case merge.(detail.library) do
        nil -> refresh_title_detail(socket)
        half -> assign(socket, :title_detail, %{detail | library: half})
      end
    else
      socket
    end
  end

  # --- Events ---

  def handle_title_event("open_title", %{"ref" => ref} = params, socket) do
    query =
      case params do
        %{"activity" => activity_id} -> [title: ref, activity: activity_id]
        _title_only -> [title: ref]
      end

    {:halt, push_patch(socket, to: path(socket, query))}
  end

  # An entity emitter — a card, a rail tile — hands an id; the host
  # resolves it to the title address, or the entity address for the
  # residue. Opening the open subject again is a no-op patch.
  def handle_title_event("select_entity", %{"id" => id}, socket) do
    query =
      case LibraryHalf.address(socket.assigns.profile.id, id) do
        {:title, ref, half} -> [title: TitleRef.param(ref)] ++ kept_view(socket, half)
        {:entity, entity_id, half} -> [entity: entity_id] ++ kept_view(socket, half)
        :not_found -> []
      end

    {:halt, push_patch(socket, to: path(socket, query))}
  end

  # BACK peels one level of containment: from a sub-view it returns to
  # the root view; from the root there is nothing above, so the modal
  # closes.
  def handle_title_event("close_title", _params, socket), do: {:halt, close_or_return(socket)}

  def handle_title_event("finish_prompt_done", _params, socket),
    do: {:halt, assign(socket, :finished_id, nil)}

  def handle_title_event(
        "select_detail_view",
        %{"view" => view},
        %{assigns: %{title_detail: %TitleDetail{} = detail}} = socket
      ),
      do:
        {:halt,
         push_patch(socket, to: path(socket, address_query(detail) ++ view_query(%{"view" => view})))}

  def handle_title_event(
        "download_mode_toggle",
        _params,
        %{assigns: %{title_detail: %TitleDetail{}}} = socket
      ), do: {:halt, update(socket, :modal_state, &%{&1 | open_menu: toggle_menu(&1.open_menu, :mode)})}

  def handle_title_event(
        "download_scope_toggle",
        _params,
        %{assigns: %{title_detail: %TitleDetail{}}} = socket
      ), do: {:halt, update(socket, :modal_state, &%{&1 | open_menu: toggle_menu(&1.open_menu, :scope)})}

  def handle_title_event(
        "download_menu_close",
        _params,
        %{assigns: %{title_detail: %TitleDetail{}}} = socket
      ), do: {:halt, update(socket, :modal_state, &%{&1 | open_menu: nil})}

  def handle_title_event(
        "download_grab_rest_toggle",
        _params,
        %{assigns: %{title_detail: %TitleDetail{}}} = socket
      ), do: {:halt, update(socket, :modal_state, &ModalState.toggle_grab_rest/1)}

  # The social capsule shares the one open-menu slot: opening it closes
  # a Download menu, and the reverse.
  def handle_title_event(
        "social_panel_toggle",
        _params,
        %{assigns: %{title_detail: %TitleDetail{}}} = socket
      ),
      do: {:halt, update(socket, :modal_state, &%{&1 | open_menu: toggle_menu(&1.open_menu, :social)})}

  def handle_title_event(
        "social_panel_close",
        _params,
        %{assigns: %{title_detail: %TitleDetail{}}} = socket
      ), do: {:halt, update(socket, :modal_state, &%{&1 | open_menu: nil})}

  # A closed set, mapped explicitly by `ModalState`: `String.to_existing_atom/1`
  # would depend on whether the atoms happen to be loaded yet. An unknown
  # choice changes nothing.
  def handle_title_event(
        "download_scope",
        %{"choice" => choice},
        %{assigns: %{title_detail: %TitleDetail{}}} = socket
      ) do
    case ModalState.parse_scope_choice(choice) do
      {:ok, scope} ->
        {:halt, update(socket, :modal_state, &ModalState.choose_scope(&1, scope))}

      :error ->
        {:halt, socket}
    end
  end

  # The main segment sends no mode (the person's default); the menu item
  # names the other one. A movie has one scope, so it sends none.
  def handle_title_event(
        "download",
        params,
        %{assigns: %{title_detail: %TitleDetail{} = detail}} = socket
      ) do
    mode = PlanningMode.parse_mode(params["mode"], detail.planning_mode)
    state = socket.assigns.modal_state
    scope = if detail.title.media_type == :tv_series, do: state.download_scope

    # The switch beside the scope is the person's own act on the
    # watchlist, taken with the click: Grab, caught up as of now
    # (`ReleaseTracking.Onboarding`), so what has aired is the download's
    # and what is still to come is the rung's (ADR-066).
    socket =
      if state.grab_rest and Logic.grab_rest_offered?(detail, state, socket.assigns.today),
        do: Acquisition.apply_rung(socket, detail.title, :grab, %{}),
        else: socket

    # The act owns its ending: auto-select flashes and leaves through the
    # host's `download_started/1`; a manual plan is pending and the modal
    # stays for its board; choosing episodes leaves for the picker.
    socket = update(socket, :modal_state, &%{&1 | open_menu: nil})
    {:halt, Acquisition.start_download(socket, detail.title, mode, scope, :leave)}
  end

  def handle_title_event(
        "activity_delete",
        _params,
        %{
          assigns: %{
            title_detail: %TitleDetail{
              activity: %{activity: %{id: id, kind: kind}, author: %Person{own?: true}}
            }
          }
        } = socket
      ) do
    case Activities.delete(id) do
      {:ok, _activity} ->
        {:halt,
         socket
         |> put_flash(:info, String.capitalize(ActivityWords.noun(kind)) <> " withdrawn")
         |> close_title()}

      {:error, _reason} ->
        {:halt, put_flash(socket, :error, "Only your own activity can be deleted")}
    end
  end

  # Caught up (M16): the verb's one write path, `ReleaseTracking.catch_up/2`
  # — the latest aired episode from the button, a chosen pair from the
  # card's selects. The rebuild it ends with broadcasts `releases_updated`,
  # which refreshes every host; the open detail refreshes at once.
  def handle_title_event("caught_up", %{"ref" => param} = params, socket) do
    with {:ok, {tmdb_id, :tv_series}} <- TitleRef.parse(param),
         %ReleaseTracking.Item{} = item <- ReleaseTracking.get_item_by_tmdb(tmdb_id, :tv_series),
         target when target != nil <- caught_up_target(params) do
      case ReleaseTracking.catch_up(item, target) do
        :ok ->
          :ok

        {:error, reason} ->
          Log.warning(:acquisition, "caught up refused for tmdb:#{tmdb_id} — #{inspect(reason)}")
      end

      socket = update(socket, :modal_state, &%{&1 | open_menu: nil})
      {:halt, refresh_title_detail(socket)}
    else
      _not_a_followed_series -> {:halt, socket}
    end
  end

  def handle_title_event(
        "caught_up_menu_toggle",
        %{"menu" => menu},
        %{assigns: %{title_detail: %TitleDetail{}}} = socket
      )
      when menu in ["season", "episode"] do
    slot = if menu == "season", do: :caught_up_season, else: :caught_up_episode
    {:halt, update(socket, :modal_state, &%{&1 | open_menu: toggle_menu(&1.open_menu, slot)})}
  end

  def handle_title_event(
        "caught_up_menu_close",
        _params,
        %{assigns: %{title_detail: %TitleDetail{}}} = socket
      ), do: {:halt, update(socket, :modal_state, &%{&1 | open_menu: nil})}

  def handle_title_event("set_rung", %{"choice" => choice, "ref" => param}, socket)
      when choice in @rungs do
    case title_for_param(socket, param) do
      %Title{} = title ->
        socket =
          Acquisition.apply_rung(
            socket,
            title,
            rung_atom(choice),
            provenance(socket.assigns.title_detail)
          )

        {:halt, refresh_title_detail(socket)}

      nil ->
        {:halt, socket}
    end
  end

  # The acceptance is keyed by TMDB identity, not by tracked title, so
  # resetting it neither needs nor touches one (ADR-063 §2) — but only
  # the open title's.
  def handle_title_event("reset_lower_quality", %{"ref" => param}, socket) do
    with {:ok, ref} <- TitleRef.parse(param),
         %TitleDetail{ref: ^ref} <- socket.assigns.title_detail do
      {tmdb_id, media_type} = ref
      {:ok, _params} = TitleDownloadParams.put(tmdb_id, media_type, %{min_quality: nil})
      {:halt, refresh_title_detail(socket)}
    else
      _stale_or_unknown -> {:halt, socket}
    end
  end

  # Refresh from TMDB (UIDR-044): one check of the open title, off the
  # view, for either surface; the result lands in `handle_title_async/3`.
  def handle_title_event("refresh_from_tmdb", %{"ref" => param}, socket) do
    with {:ok, ref} <- TitleRef.parse(param),
         %TitleDetail{ref: ^ref} <- socket.assigns.title_detail do
      socket =
        socket
        |> update(:modal_state, &%{&1 | tmdb_checking: true})
        |> start_async({:refresh_from_tmdb, ref}, fn -> Store.check(ref) end)

      {:halt, socket}
    else
      _stale_or_unknown -> {:halt, socket}
    end
  end

  # The artwork is the detail's own — already resolved on open and
  # refreshed by the live preview.
  def handle_title_event(
        "review_open",
        _params,
        %{assigns: %{title_detail: %TitleDetail{title: %Title{} = title} = detail}} = socket
      ),
      do:
        {:halt,
         ReviewFlow.open(socket, title, detail.poster_url, Logic.own_review(detail.social_activity))}

  # Play needs no modal: the hero and the cards fire it too (UIDR-027).
  def handle_title_event("play", %{"id" => id}, socket), do: {:halt, LibraryEvents.play(socket, id)}

  # --- The toolbar's verbs ---
  #
  # The bookmark, the one-click Download and Ignore on a title shown
  # outside its detail (UIDR-038 rule 4; campaign `discovery.md`,
  # decision 16): the Feed's row, the person page's row, a Search
  # tile. Each names the title by ref and an optional `activity` for a
  # friend's provenance, and reads the fact fresh — a toolbar drawn
  # before a change sets what the title's rung allows now, never what
  # the drawing believed.
  def handle_title_event("title_list", %{"ref" => param} = params, socket) do
    case title_for_param(socket, param) do
      %Title{} = title ->
        socket =
          case Watchlist.rung(title.tmdb_id, title.media_type) do
            rung when rung in [nil, :ignored] ->
              Acquisition.apply_rung(socket, title, :list, activity_provenance(params))

            :list ->
              Acquisition.apply_rung(socket, title, :off, %{})

            _following ->
              socket
          end

        {:halt, refresh_title_detail(socket)}

      nil ->
        {:halt, socket}
    end
  end

  # The plain Download performs the default planning mode on the default
  # scope (the first missing season for a series); the full control is in the detail. A
  # title the library owns, or one a plan or pursuit already holds, has
  # nothing to start.
  def handle_title_event("title_download", %{"ref" => param}, socket) do
    case title_for_param(socket, param) do
      %Title{} = title ->
        ref = {title.tmdb_id, title.media_type}

        if downloads?(socket) and Library.ExternalIds.tmdb_owners([ref]) == %{} and
             TitleStates.for_refs([ref]) == %{} do
          scope = if title.media_type == :tv_series, do: :first_missing_season

          {:halt, Acquisition.start_download(socket, title, PlanningMode.value(), scope, :stay)}
        else
          {:halt, socket}
        end

      nil ->
        {:halt, socket}
    end
  end

  # The rung the title had is kept for Undo; nil is Off.
  def handle_title_event("title_ignore", %{"ref" => param} = params, socket) do
    case title_for_param(socket, param) do
      %Title{} = title ->
        previous = Watchlist.rung(title.tmdb_id, title.media_type) || :off
        socket = Acquisition.apply_rung(socket, title, :ignored, activity_provenance(params))

        {:halt,
         socket
         |> assign(:ignore_undo, %{title: title, previous_rung: previous})
         |> refresh_title_detail()}

      nil ->
        {:halt, socket}
    end
  end

  def handle_title_event("ignore_undo", _params, %{assigns: %{ignore_undo: %{} = undo}} = socket) do
    socket = Acquisition.apply_rung(socket, undo.title, undo.previous_rung, %{})
    {:halt, socket |> assign(:ignore_undo, nil) |> refresh_title_detail()}
  end

  def handle_title_event("ignore_undo", _params, socket), do: {:halt, socket}

  def handle_title_event("ignore_undo_dismiss", _params, socket),
    do: {:halt, assign(socket, :ignore_undo, nil)}

  def handle_title_event(event, params, %{assigns: %{title_detail: %TitleDetail{library: %{}}}} = socket)
      when event in @library_events, do: {:halt, LibraryEvents.handle(event, params, socket)}

  # A modal event with no open modal (a stale click after a close), or a
  # library event without a library half, is a no-op.
  def handle_title_event(event, _params, socket) when event in @modal_events or event in @library_events,
    do: {:halt, socket}

  def handle_title_event(_event, _params, socket), do: {:cont, socket}

  # A rail pick lands on another member of the open collection — the
  # same document — and keeps the sub-view it was on.
  defp kept_view(
         %{assigns: %{title_detail: %TitleDetail{library: %{}} = open, modal_state: state}},
         half
       ) do
    if LibraryHalf.container_id(open) == half.entry.entity.id and state.view in [:info, :cast],
      do: [view: state.view],
      else: []
  end

  defp kept_view(_socket, _half), do: []

  defp toggle_menu(open, menu) when open == menu, do: nil
  defp toggle_menu(_open, menu), do: menu

  # A feed-born detail carries the review's provenance onto the
  # record the raise creates — who sent it, and what they said. It applies
  # on creation only, so re-raising an existing record leaves it alone.
  # The reader's own activity carries none; a friend's does, whether or
  # not they are still on the roster (the author is nil once removed).
  defp provenance(%TitleDetail{activity: %{author: %Person{own?: true}}}), do: %{}

  defp provenance(%TitleDetail{activity: %{activity: %{id: id, text: text}}}),
    do: TitleIntent.friend_provenance(id, text)

  defp provenance(_detail), do: %{}

  # A toolbar verb sent from a friend's activity carries the activity's
  # id; the listing then records the friend and their words. An own
  # activity, or none, records nothing.
  defp activity_provenance(%{"activity" => id}) when is_binary(id) do
    case Activities.get_row(id) do
      %{author: %Person{own?: false}, activity: %{id: id, text: text}} ->
        TitleIntent.friend_provenance(id, text)

      _own_or_none ->
        %{}
    end
  end

  defp activity_provenance(_params), do: %{}

  # The title a click names, resolved as an open is: the open detail's,
  # else by identity, else the page's in-memory copy.
  defp title_for_param(socket, param) do
    case TitleRef.parse(param) do
      {:ok, ref} ->
        {page_snapshot, _facts} = socket.view.page_facts(socket, ref, %{})
        snapshot(socket, ref, LibraryHalf.load(socket.assigns.profile.id, ref), nil, page_snapshot)

      :error ->
        nil
    end
  end

  defp rung_atom("off"), do: :off
  defp rung_atom("list"), do: :list
  defp rung_atom("follow"), do: :follow
  defp rung_atom("grab"), do: :grab
  defp rung_atom("ignored"), do: :ignored

  # --- Addresses ---

  @doc """
  The open modal's own query — its address, the sub-view and the
  activity it speaks for — for a page that patches its own params (a
  tab, a sort, a filter) and keeps the modal open across them. `[]`
  while closed.
  """
  @spec modal_query(Phoenix.LiveView.Socket.t()) :: keyword()
  def modal_query(%{assigns: %{title_detail: %TitleDetail{} = detail, modal_state: state}}) do
    address_query(detail) ++ if(state.view in [:info, :cast], do: [view: state.view], else: [])
  end

  def modal_query(_socket), do: []

  defp path(socket, query), do: socket.view.overlay_path(socket, query)

  @doc "Closes the title detail — the page's own path with no modal query."
  @spec close_title(Phoenix.LiveView.Socket.t()) :: Phoenix.LiveView.Socket.t()
  def close_title(socket), do: push_patch(socket, to: path(socket, []))

  # On a paired player the page is the viewing's OSD (`ViewingAware`): a
  # viewing starting there takes the page, so the modal Play was pressed
  # in closes with it. The host's mpv window covers the browser instead,
  # and the modal waits beneath it for the viewing's end.
  defp viewing_takes_the_page?(
         %{state: :playing, player: player},
         %{assigns: %{player: player, title_detail: %TitleDetail{}}} = socket
       ), do: ViewingAware.draws_layer?(socket)

  defp viewing_takes_the_page?(_event, _socket), do: false

  defp abandon_open(socket, flash), do: socket |> put_flash(:error, flash) |> close_title()

  defp close_or_return(%{assigns: %{title_detail: %TitleDetail{} = detail, modal_state: state}} = socket) do
    if state.view == resolve_view(detail, nil),
      do: close_title(socket),
      else: push_patch(socket, to: path(socket, address_query(detail)))
  end

  defp close_or_return(socket), do: close_title(socket)

  # The open detail's own query: the title address, or the residue's
  # entity address, and the activity it speaks for.
  defp address_query(%TitleDetail{ref: {_tmdb_id, _media_type} = ref} = detail) do
    case activity_params(detail) do
      %{"activity" => id} -> [title: TitleRef.param(ref), activity: id]
      _none -> [title: TitleRef.param(ref)]
    end
  end

  defp address_query(%TitleDetail{library: %{entry: %{entity: %{id: id}}}}), do: [entity: id]

  defp view_query(%{"view" => view}) when view in ["info", "cast"], do: [view: view]
  defp view_query(_params), do: []

  # What stood in the way of a fetched open, and for the key, where it is set.
  defp tmdb_needed_flash,
    do: "Opening a title that isn't on your lists needs a TMDB API key. Add one in Settings under TMDB."

  defp no_such_title_flash({_tmdb_id, :movie}), do: "TMDB has no movie with that id."
  defp no_such_title_flash({_tmdb_id, :tv_series}), do: "TMDB has no TV series with that id."

  defp tmdb_unreachable_flash, do: "TMDB didn't answer, so the title couldn't be opened."
end
