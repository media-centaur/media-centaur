defmodule MediaCentaur.Topics do
  @moduledoc """
  PubSub topic constants and the transport that carries them. Centralises
  all topic strings so typos become compile-time failures instead of
  silent subscription misses.

  ## Transport (ADR-060)

  `publish/2`, `subscribe/1` and `unsubscribe/1` wrap `Phoenix.PubSub` so
  this is the only module that names the `MediaCentaur.PubSub` server.
  Enforced by the `MC0025 PubSubTransport` Credo check.

      Topics.subscribe(Topics.review_updates())
      Topics.publish(Topics.review_updates(), message)

  Topic names stay zero-arity functions rather than atoms on purpose: a
  misspelt `Topics.review_updates()` fails to compile, which is the whole
  point of the module, while a misspelt `:review_updates` would be a
  silently missed subscription.

  **Prefer a context's own seams over calling these directly.** A topic
  with a closed message set has an `Events.broadcast/1` chokepoint that
  owns its typed payloads, and most contexts expose a `subscribe/0`
  facade (MC0003). Reach for `publish/2` only from inside the owning
  context.

  ## Taxonomy (ADR-041)

  Topics fall into one of three roles. Pick the right one when adding
  a new topic — the role determines who broadcasts and who subscribes.

  ### 1. Source topics (canonical events)

  Carry canonical events about the truth. Only the source-of-truth
  context broadcasts on these. Other contexts and Cache.Workers
  subscribe.

  | Topic | Owner | Carries |
  |-------|-------|---------|
  | `library:updates` | `Library` | `{:entities_changed, %EntitiesChanged{}}` |
  | `library:deletions` | `Library` | `{:containers_deleted, %ContainersDeleted{}}` |
  | `library:commands` | `Library` | external write commands |
  | `library:file_events` | `Library` | per-file lifecycle |
  | `library:watch_completed` | `Library` | `{:entity_watch_completed, record, actor}`: every playback finish, and Mark watched on an unmarked item |
  | `library:availability` | `Library.MediaFileAvailability` | `{:availability_changed, dir, state}` |
  | `library:progress` | `Library.Progress` | `{:progress_ticked, _}`, `{:progress_flushed, _}` (each naming its `profile_id`), `{:progress_hydrated, _}` |
  | `playback:events` | `Playback` | progress + state-change events, each naming its `profile_id` (`PlaybackFailed` excepted) and its `player` |
  | `playback:viewing:<player>` | `Playback.Events` | one topic per player (`playback_viewing/1`, `Playback.subscribe_viewing/1`): `{:viewing, %Viewing{}}` on attach, on every discrete change and on position once a second, then `{:viewing_ended, _}` |
  | `watch_history:events` | `WatchHistory` | `{:watch_events_created, events, actor}` (one per completion, its events in episode order; actor: `Profiles.Actor` or nil, ADR-082), `{:watch_event_deleted, _}` |
  | `release_tracking:updates` | `ReleaseTracking` | `{:releases_updated, _}`, `{:item_removed, _, _}`, `{:tracking_sweep_completed}` |
  | `acquisition:updates` | `Acquisition` | grab lifecycle |
  | `acquisition:queue` | `Downloads` | download-client queue snapshots (topic name kept — rename deferred) |
  | `acquisition:search` | `Acquisition` | per-search results |
  | `settings:updates` | `Settings` | per-key changes |
  | `config:updates` | `Config` | TOML reload |
  | `capabilities:updates` | `Capabilities` | service-readiness flips |
  | `integration_availability:updates` | `IntegrationAvailability` | `{:integration_availability_changed, integration, state}` |
  | `controls:updates` | `Controls` | global control changes |
  | `watcher:state` | `Watcher` | dir-watch state transitions |
  | `review:intake` | `Review` | inbound files awaiting review |
  | `watchlist:updates` | `Watchlist.Events` | `{:title_intent_changed, %RungChanged{}}` — one message: a rung moved (ADR-060 typed struct) |
  | `social:updates` | `Social.Events` | `{:identity_changed, _}`, `{:relay_added, _}`, `{:relay_changed, _}`, `{:relay_removed, _}`, `{:friend_added, _}`, `{:contact_changed, _}`, `{:friend_removed, _}`, `{:members_changed, _}`, `{:profile_updated, _}` |
  | `social:connections` | `Social.Connections.Owner` | `{:relay_connection, url, message}` — re-broadcast of `Nostr.Connection` owner messages |
  | `activities:updates` | `Activities.Events` | `{:activity_received, _}`, `{:activity_sent, _}`, `{:activity_deleted, _}` |
  | `apps:updates` | `Apps.Events` | `{:app_artwork_changed, _}` — a role's art landed, was replaced or removed |
  | `profiles:updates` | `Profiles.Events` | `{:profile_added, _}`, `{:profile_changed, _}`, `{:profile_removed, _}` — each a typed struct (ADR-060) |
  | `players:updates` | `Players.Events` | `{:player_paired, _}`, `{:player_removed, _}`, `{:pairing_changed, _}` — each a typed struct (ADR-060) |
  | `review:updates` | `Review.Events` | `{:file_added, _}`, `{:files_approved, _}`, `{:file_reviewed, _}` — typed structs, ADR-060's worked example |
  | `pipeline:input`, `:matched`, `:images`, `:publish` | `Pipeline` | per-stage progress |
  | `pipeline:stats` | `Pipeline.Stats`, `Pipeline.Image.Stats` | `{:pipeline_stats_updated, :content \| :image}` — coalesced; read the snapshot with `get_snapshot/0` |
  | `console:logs` | `Console` | log stream for the in-app drawer |
  | `service:journal` | `Service` | systemd-journal mirror |
  | `self_update:status`, `:progress` | `SelfUpdate` | release self-update lifecycle |
  | `error_reports:updates` | `ErrorReports` | error-report intake |
  | `integration_health:updates` | `IntegrationHealth` | `{:integration_health_changed, %Status{}}` |
  | `episode_mapping:updates` | `EpisodeMapping` | awaiting-file changes |

  ### 2. Derived view topics (`*:views`)

  Emitted by `Cache.Worker`-driven projections after each ETS
  rebuild. **LiveViews subscribe here, never to source topics for
  cache-driven data.** Payload shape: `{:*_view_updated, view_id}`.

  | Topic | Emitted by | Payloads |
  |-------|-----------|----------|
  | `library:views` | `Library.Views.*` projections | `{:library_view_updated, :browse \| :search \| :continue_watching \| :hero_candidates \| :recently_added}`; Detail is the 3-tuple `{:library_view_updated, :detail, playable_item_id \| :all}` |
  | `release_tracking:views` | `ReleaseTracking.Views.*` projections | `{:release_tracking_view_updated, :coming_up}` |
  | `watch_history:views` | `WatchHistory.Views.*` projections | `{:watch_history_view_updated, :summary}` |
  | `status:views` | `Status.Views.*` projections | `{:status_view_updated, :overview \| :storage}` |
  | `shell:badges` | `MediaCentaurWeb.ShellBadges` projection | `{:shell_badges_updated}` |

  Adding a new projection that needs its own derived topic: prefer
  one topic per source-context (e.g. `watch_history:views` for any
  WatchHistory.Views.*) over a single firehose. Per-context topics
  let LiveViews subscribe only to the contexts they actually consume.

  ### 3. Internal coordination

  Not for cross-context use; documented here so the boundary stays
  visible. Currently empty — most cross-process coordination flows
  through one of the above.

  ## Discipline

  * Topic strings live here, not inline in modules. Typos surface as
    compile errors when `Topics.foo()` is misspelt; inline strings
    silently fail to deliver.
  * A topic with a closed message set gets an `Events` module in its
    owning context — one file, a struct per message with
    `@enforce_keys`, one `broadcast/1` (ADR-060). `Library.Events`,
    `Playback.Events` and `Review.Events` are the worked examples;
    MC0013, MC0012 and MC0026 pin them. New topics start this way;
    existing bare-tuple topics convert when someone is already changing
    the context, never in a sweep.
  * Source events name the *fact* (`:entity_progress_updated`),
    derived events name the *view* (`:library_view_updated`). The
    discriminator is the second tuple element.
  * If you find yourself subscribing to a source topic from a
    LiveView for cache-driven data, stop — either the projection is
    missing, or it should be broadcasting on a derived topic. See
    `MediaCentaur.Cache` moduledoc for the projection pattern.
  """
  use Boundary, top_level?: true, check: [in: false, out: false]

  @pubsub MediaCentaur.PubSub

  @doc """
  Broadcast `message` to every subscriber of `topic`.

  The transport seam from ADR-060: this module owns the PubSub server
  name, so no caller has to know it. Pair the topic accessor with the
  publish call — `Topics.publish(Topics.review_updates(), msg)`.

  Prefer publishing through the owning context's `Events.broadcast/1`
  rather than calling this directly; that is where the typed payload
  and its `@enforce_keys` guarantee live. This function is the layer
  underneath it.
  """
  @spec publish(String.t(), term()) :: :ok | {:error, term()}
  def publish(topic, message) when is_binary(topic) do
    Phoenix.PubSub.broadcast(@pubsub, topic, message)
  end

  @doc "Subscribe the calling process to `topic`."
  @spec subscribe(String.t()) :: :ok | {:error, term()}
  def subscribe(topic) when is_binary(topic) do
    Phoenix.PubSub.subscribe(@pubsub, topic)
  end

  @doc "Unsubscribe the calling process from `topic`."
  @spec unsubscribe(String.t()) :: :ok
  def unsubscribe(topic) when is_binary(topic) do
    Phoenix.PubSub.unsubscribe(@pubsub, topic)
  end

  def library_updates, do: "library:updates"
  def library_deletions, do: "library:deletions"
  def library_additions, do: "library:additions"
  def library_file_events, do: "library:file_events"
  def library_watch_completed, do: "library:watch_completed"
  def library_availability, do: "library:availability"
  def library_progress, do: "library:progress"
  def pipeline_input, do: "pipeline:input"
  def pipeline_matched, do: "pipeline:matched"
  def pipeline_images, do: "pipeline:images"
  def pipeline_publish, do: "pipeline:publish"
  def pipeline_stats, do: "pipeline:stats"
  def playback_events, do: "playback:events"
  @doc "Paired players' channels opening and closing (`Playback.subscribe_connections/0`)."
  def playback_connections, do: "playback:connections"
  @doc "One player's viewing stream (`Playback.subscribe_viewing/1`): `:host`, or a paired player's id."
  def playback_viewing(player), do: "playback:viewing:#{player}"
  def dir_state, do: "watcher:state"
  def review_intake, do: "review:intake"
  def review_updates, do: "review:updates"
  def watchlist_updates, do: "watchlist:updates"
  def social_updates, do: "social:updates"
  def social_connections, do: "social:connections"
  def activities_updates, do: "activities:updates"
  def apps_updates, do: "apps:updates"
  def profiles_updates, do: "profiles:updates"
  def players_updates, do: "players:updates"
  def settings_updates, do: "settings:updates"
  def config_updates, do: "config:updates"
  def release_tracking_updates, do: "release_tracking:updates"

  @doc "`{:tmdb_title_changed, {tmdb_id, media_type}}` when a stored TMDB title's payload changed (`MediaCentaur.TMDB.Store`)."
  def tmdb_titles, do: "tmdb:titles"

  @doc "`{:new_releases_changed}` when the New Releases shelf membership was rewritten (`MediaCentaur.NewReleases`)."
  def new_releases_updates, do: "new_releases:updates"

  def watch_history_events, do: "watch_history:events"
  def console_logs, do: "console:logs"
  def service_journal, do: "service:journal"
  def acquisition_updates, do: "acquisition:updates"
  def acquisition_queue, do: "acquisition:queue"
  def acquisition_search, do: "acquisition:search"
  def capabilities_updates, do: "capabilities:updates"

  @doc "`{:integration_availability_changed, integration, state}` on every up/down transition (`MediaCentaur.IntegrationAvailability`)."
  def integration_availability_updates, do: "integration_availability:updates"

  def self_update_status, do: "self_update:status"
  def self_update_progress, do: "self_update:progress"
  def controls_updates, do: "controls:updates"
  def error_reports, do: "error_reports:updates"
  def library_views, do: "library:views"
  def release_tracking_views, do: "release_tracking:views"
  def watch_history_views, do: "watch_history:views"
  def status_views, do: "status:views"
  def shell_badges, do: "shell:badges"
  def integration_health, do: "integration_health:updates"
  def episode_mapping_updates, do: "episode_mapping:updates"
end
