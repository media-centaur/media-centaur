defmodule MediaCentaur.Acquisition.Target do
  @moduledoc """
  A specific release the pursuit is chasing — one attempt at acquiring
  the goal described by the pursuit's recipe.

  A pursuit has many targets over its lifetime (history of attempts);
  each unit references its current attempt via `unit.current_target_id`
  (ADR-055).
  The recipe and quality preferences live on the pursuit; the target
  only carries per-attempt facts.

  ## Status lifecycle

      grabbing ─┬─► acquired  (Prowlarr accepted the chosen release)
                ├─► failed    (Prowlarr refused it; each covered unit
                │              gets a new seeking target)
                └─► cancelled

      seeking ─┬─► acquired  (Prowlarr accepted the release)
               ├─► failed    (max attempts reached without success)
               └─► cancelled (item removed, file appeared in library,
                              or user disabled)

      acquired ─┬─► succeeded (file landed in the library)
                ├─► failed    (the release cannot become a library file)
                └─► cancelled (user cancels the specific target)

  Terminal states: `succeeded`, `failed`, `cancelled`. The
  `PursueTarget` worker reads the row on every wake and exits cleanly
  when it finds a terminal state. Manual picks land directly in
  `acquired`.

  Snoozed-between-attempts is *not* a status value — Oban's
  `scheduled_at` on the worker job is the authoritative "when will we
  try again" signal. The target stays in `seeking` while the job is
  scheduled.

  ## Download observation

  A target is one grab of one *release*, and a release is one download at the
  download client (`Pursuits.TargetUnit` — a pack covers many units but is
  still one target). So the target is where everything observed about that
  download is recorded: `first_seen_in_queue_at`, `last_queue_state`,
  `last_queue_health`, and the durable `torrent_hash` / `content_path` link.
  `Pursuits.Observations` is the only writer. `Pursuits.Stage` reads them into
  a lifecycle position for display; `Pursuits.Snapshots` reads the open
  observation windows (`stall_first_seen_at`, `zero_seeders_first_seen_at`)
  into the inputs `Pursuits.Policy` decides on.

  `status: "acquired"` means the *hand-off* succeeded — Prowlarr accepted the
  grab, or the user picked the release. It says nothing about the download
  client having the item. `first_seen_in_queue_at` is the fact that does.

  ## What the latest run came to

  `last_attempt_at` and `last_attempt_outcome` record the target's most
  recent run for the status line: `acquired`, a hold
  (`prowlarr_error`, `download_client_unavailable`), or a search that stopped
  to ask (`needs_decision`, `pack_offered`). Nothing counts runs. A search
  runs once: it chooses a release, asks, or ends its unit
  (`Jobs.PursueTarget`).

  ## Pillar placement (ADR-041)

  Pillar 1. Target lifecycle plainly needs durability — `seeking`,
  `acquired` must survive restart so the worker can pick up where it
  left off. Diagnostic fields (`last_attempt_at`,
  `last_attempt_outcome`) stay co-located for post-restart UX
  continuity on a desktop app that restarts for in-place updates.
  """
  use Ecto.Schema
  import Ecto.Changeset

  alias MediaCentaur.Acquisition.InfoHash
  alias MediaCentaur.Search.{Quality, SearchResult}

  @primary_key {:id, Ecto.UUID, autogenerate: true}
  @foreign_key_type Ecto.UUID
  @timestamps_opts [type: :utc_datetime]

  schema "acquisition_targets" do
    field :pursuit_id, Ecto.UUID
    field :title, :string
    field :status, :string, default: "seeking"
    # When the worker will next wake up for this seeking target. Read by
    # PursuitStatus so the row can say "next attempt in 2h 15m" without
    # querying Oban. Written by PursueTarget in the same transaction
    # that schedules the snooze; nulled on terminal transitions.
    field :next_attempt_at, :utc_datetime
    # `quality` is the OUTCOME — captured tier of the actual acquired
    # release. The bounds live on the pursuit's recipe.
    field :quality, :string
    field :acquired_at, :utc_datetime
    field :last_attempt_at, :utc_datetime
    field :last_attempt_outcome, :string
    field :cancelled_at, :utc_datetime
    field :cancelled_reason, :string
    # Why this release cannot become a library file: the download client's own
    # words (SABnzbd's fail message), what is wrong with the torrent's file
    # list (`Acquisition.DeliveredFiles`), both written by
    # `Pursuits.Observations` on the snapshot that shows it, or the episodes
    # it finished without (`Pursuits.LibraryReconciler`). Written once.
    field :failure_reason, :string
    field :origin, :string, default: "auto"
    field :prowlarr_guid, :string
    # The release chosen for a `grabbing` target (`SearchResult.to_map/1`),
    # stored so its grab never depends on the corpus keeping the candidate.
    field :release, :map
    field :release_title, :string
    # Durable link to the download's file, captured on first observation of
    # the torrent in the queue. `torrent_hash` is qBittorrent's infohash;
    # `content_path` is the on-disk path the download lands at — which the
    # pipeline carries unchanged into review and the library, so it's an
    # exact key for resolving the pursuit's lifecycle stage even after the
    # client drops the completed torrent.
    field :torrent_hash, :string
    field :content_path, :string
    # Download observation — what we have seen of this target's download at
    # the download client. `first_seen_in_queue_at` is write-once and is the
    # stage fact: absent after a grab means "not at the client yet", present
    # with the download now gone means "left the client". Absence of a live
    # queue item alone means neither. `last_queue_state`/`last_queue_health`
    # are the last observed telemetry, kept only so the observation pass can
    # detect transitions across ticks. All three are written solely by
    # `Pursuits.Observations`.
    field :first_seen_in_queue_at, :utc_datetime
    # When the client answered, after the hand-off window, without ever
    # having shown the release: it never took it. Write-once.
    field :handoff_missed_at, :utc_datetime
    field :last_queue_state, :string
    field :last_queue_health, :string
    # Open observation windows feeding `Pursuits.Policy`: set on the first
    # tick the signal is present, preserved while it persists, cleared on
    # recovery. Readings of one download, so they live with it rather than on
    # each unit the release covers.
    field :stall_first_seen_at, :utc_datetime
    field :zero_seeders_first_seen_at, :utc_datetime

    # When the torrent's file list was looked at. Write-once — a torrent's
    # files do not change.
    field :files_checked_at, :utc_datetime

    timestamps()
  end

  @type t :: %__MODULE__{}

  @doc """
  Records everything one sighting of this target's download at the client
  establishes: its stable identity (`torrent_hash`, `content_path`), the
  first-sighting stamp, and the telemetry observed this tick.

  `torrent_hash`, `content_path` and `first_seen_in_queue_at` are
  **write-once** — an already-captured value is never overwritten, so a later
  snapshot (the torrent reappearing under a changed content path mid-move,
  say) can't clobber the original. `last_queue_state`/`last_queue_health` are
  the opposite: they carry the latest reading and are overwritten every time
  it changes.

  Returns an unchanged changeset when the sighting establishes nothing new,
  so the caller can skip the write — the observation pass runs on every queue
  snapshot and a steady download must not write a row per tick.
  """
  @spec observation_changeset(t(), %{
          optional(:torrent_hash) => String.t() | nil,
          optional(:content_path) => String.t() | nil,
          optional(:last_queue_state) => String.t() | nil,
          optional(:last_queue_health) => String.t() | nil,
          optional(:first_seen_in_queue_at) => DateTime.t()
        }) :: Ecto.Changeset.t()
  def observation_changeset(%__MODULE__{} = target, attrs) do
    target
    |> cast(attrs, [
      :torrent_hash,
      :content_path,
      :first_seen_in_queue_at,
      :last_queue_state,
      :last_queue_health
    ])
    |> keep_existing(:torrent_hash, target.torrent_hash)
    |> keep_existing(:content_path, target.content_path)
    |> keep_existing(:first_seen_in_queue_at, target.first_seen_in_queue_at)
    |> discard_unchanged()
  end

  @doc """
  Records the look at the download's file list, on top of an in-progress
  observation changeset. Write-once: a target already checked is left as
  it is.
  """
  @spec files_changeset(Ecto.Changeset.t(), DateTime.t(), String.t() | nil) :: Ecto.Changeset.t()
  def files_changeset(
        %Ecto.Changeset{data: %__MODULE__{files_checked_at: nil}} = changeset,
        %DateTime{} = now,
        problem
      ) do
    changeset
    |> put_change(:files_checked_at, now)
    |> failure_changeset(problem)
  end

  def files_changeset(%Ecto.Changeset{} = changeset, %DateTime{}, _problem), do: changeset

  @doc """
  Records why the release cannot become a library file, on top of an
  in-progress observation changeset. Write-once, and only for a download the
  app is still waiting on: a target that has ended keeps the ending it had.
  `nil` records nothing.
  """
  @spec failure_changeset(Ecto.Changeset.t(), String.t() | nil) :: Ecto.Changeset.t()
  def failure_changeset(
        %Ecto.Changeset{data: %__MODULE__{status: "acquired", failure_reason: nil}} = changeset,
        reason
      )
      when is_binary(reason), do: put_change(changeset, :failure_reason, reason)

  def failure_changeset(%Ecto.Changeset{} = changeset, _reason), do: changeset

  @doc """
  Records that the download client never took the release: it answered at
  `now` without it, and has never shown it. Write-once, and only for a
  handed-off release the app is still waiting on; otherwise unchanged.
  """
  @spec handoff_missed_changeset(t(), DateTime.t()) :: Ecto.Changeset.t()
  def handoff_missed_changeset(
        %__MODULE__{status: "acquired", first_seen_in_queue_at: nil, handoff_missed_at: nil} = target,
        %DateTime{} = now
      ), do: change(target, handoff_missed_at: now)

  def handoff_missed_changeset(%__MODULE__{} = target, %DateTime{}), do: change(target)

  @doc """
  Opens, holds or clears the observation windows `Pursuits.Policy` decides on,
  on top of an in-progress observation changeset.

  A window opens on the first tick its signal is present, is preserved for as
  long as it persists, and is cleared the moment the download recovers — so
  the window always measures one unbroken run of the signal. A window that did
  not move adds no change, leaving the caller free to skip the write.
  """
  @spec window_changeset(Ecto.Changeset.t(),
          stalling: boolean(),
          no_seeders: boolean(),
          now: DateTime.t()
        ) ::
          Ecto.Changeset.t()
  def window_changeset(%Ecto.Changeset{data: %__MODULE__{} = target} = changeset, opts) do
    now = Keyword.fetch!(opts, :now)

    changeset
    |> put_change(
      :stall_first_seen_at,
      next_window(target.stall_first_seen_at, Keyword.fetch!(opts, :stalling), now)
    )
    |> put_change(
      :zero_seeders_first_seen_at,
      next_window(target.zero_seeders_first_seen_at, Keyword.fetch!(opts, :no_seeders), now)
    )
  end

  defp next_window(existing, true, now), do: existing || now
  defp next_window(_existing, false, _now), do: nil

  defp keep_existing(changeset, field, nil), do: delete_change_if_nil(changeset, field)
  defp keep_existing(changeset, field, existing), do: force_change(changeset, field, existing)

  # `cast/3` drops nil values only when the field is already nil, so a nil in
  # `attrs` for an unset field is a no-op already; this keeps the intent
  # explicit and symmetrical with the set case.
  defp delete_change_if_nil(changeset, field) do
    case fetch_change(changeset, field) do
      {:ok, nil} -> delete_change(changeset, field)
      _ -> changeset
    end
  end

  # `force_change/3` above re-adds every write-once field as a "change" even
  # when the value is identical. Strip the ones that match the loaded record so
  # `changeset.changes` is empty when nothing actually moved.
  defp discard_unchanged(changeset) do
    Enum.reduce(changeset.changes, changeset, fn {field, value}, acc ->
      if Map.get(changeset.data, field) == value, do: delete_change(acc, field), else: acc
    end)
  end

  @doc """
  Builds a new target in `grabbing` for a chosen release: the release is
  stored and its grab is owed (`Jobs.GrabTarget`). Options: `pursuit_id:`,
  `title:`, `origin:`.
  """
  @spec grabbing_changeset(SearchResult.t(), keyword()) :: Ecto.Changeset.t()
  def grabbing_changeset(%SearchResult{} = result, opts) do
    change(%__MODULE__{},
      pursuit_id: Keyword.fetch!(opts, :pursuit_id),
      title: Keyword.fetch!(opts, :title),
      origin: Keyword.fetch!(opts, :origin),
      status: "grabbing",
      prowlarr_guid: result.guid,
      release_title: result.title,
      release: SearchResult.to_map(result)
    )
  end

  @doc """
  Moves a `seeking` target to `grabbing` for the release its search chose:
  the release is stored and its grab is owed (`Jobs.GrabTarget`), as for a
  target born grabbing (`grabbing_changeset/2`).
  """
  @spec choose_changeset(t(), SearchResult.t()) :: Ecto.Changeset.t()
  def choose_changeset(%__MODULE__{status: "seeking"} = target, %SearchResult{} = result) do
    change(target,
      status: "grabbing",
      prowlarr_guid: result.guid,
      release_title: result.title,
      release: SearchResult.to_map(result),
      last_attempt_outcome: nil,
      next_attempt_at: nil
    )
  end

  @doc "The release a `grabbing` target was written for."
  @spec chosen_release(t()) :: SearchResult.t()
  def chosen_release(%__MODULE__{release: release}) when is_map(release),
    do: SearchResult.from_map(release)

  @doc "Builds a new target in `seeking` status for a pursuit."
  def create_changeset(attrs) do
    %__MODULE__{}
    |> cast(attrs, [:pursuit_id, :title, :origin])
    |> validate_required([:pursuit_id, :title])
    |> put_change(:status, "seeking")
  end

  @doc """
  Builds a target directly in `acquired` from a manual user pick — used
  by `Commands.PickTarget` after the user chooses a release from the
  decision card or the manual-search results.
  """
  @spec acquired_changeset(SearchResult.t(), keyword()) :: Ecto.Changeset.t()
  def acquired_changeset(%SearchResult{} = result, opts) do
    pursuit_id = Keyword.fetch!(opts, :pursuit_id)
    origin = Keyword.get(opts, :origin, "manual")
    now = DateTime.utc_now(:second)
    quality_label = Quality.label(result.quality)

    %__MODULE__{}
    |> cast(%{pursuit_id: pursuit_id, title: result.title, origin: origin}, [
      :pursuit_id,
      :title,
      :origin
    ])
    |> change(
      status: "acquired",
      quality: quality_label,
      release_title: result.title,
      prowlarr_guid: result.guid,
      acquired_at: now,
      last_attempt_at: now,
      last_attempt_outcome: "acquired",
      next_attempt_at: nil
    )
    |> maybe_put_hash(Keyword.get(opts, :torrent_hash) || InfoHash.from_search_result(result))
    |> validate_required([:pursuit_id, :title])
  end

  @doc """
  Transitions a `seeking` target to `acquired` after the auto-pick worker
  picks a release. Used by `Jobs.PursueTarget`.

  `torrent_hash` is the infohash derived from the picked release at grab
  time (`InfoHash.from_search_result/1`), already normalized — captured
  so the pursuit pairs with its live torrent by exact key rather than the
  tracker-mangled name. Nil when the indexer exposed no hash; it is then
  omitted from the changeset (never written as a nil clobber) and
  `DownloadIdentity` backfills it from the observed queue item.
  """
  def acquire_changeset(target, quality, release_title \\ nil, prowlarr_guid \\ nil, torrent_hash \\ nil) do
    now = DateTime.utc_now(:second)

    target
    |> change(
      status: "acquired",
      quality: quality,
      release_title: release_title,
      prowlarr_guid: prowlarr_guid,
      acquired_at: now,
      last_attempt_at: now,
      last_attempt_outcome: "acquired",
      next_attempt_at: nil
    )
    |> maybe_put_hash(torrent_hash)
  end

  # Capture the infohash only when we have one — never overwrite with nil,
  # so a hash-less grab leaves the field for `DownloadIdentity` to backfill.
  defp maybe_put_hash(changeset, nil), do: changeset

  defp maybe_put_hash(changeset, hash) when is_binary(hash),
    do: put_change(changeset, :torrent_hash, hash)

  @doc """
  Records what the target's latest run came to, for the status line: the
  infrastructure was unavailable (Prowlarr down, the download client
  unreachable), or the search ended by handing a decision to the user.
  """
  def outcome_changeset(target, outcome) do
    change(target,
      last_attempt_at: DateTime.utc_now(:second),
      last_attempt_outcome: outcome
    )
  end

  # Outcomes that end a search's job by asking a person to pick.
  @asked_outcomes ~w(needs_decision pack_offered)

  @doc "True when the search asked a person to pick: its job is over, though it still reads `seeking`."
  @spec stopped_to_ask?(t()) :: boolean()
  def stopped_to_ask?(%__MODULE__{status: "seeking", last_attempt_outcome: outcome}),
    do: outcome in @asked_outcomes

  def stopped_to_ask?(%__MODULE__{}), do: false

  @doc "True when the search stopped to ask about a pack, the only release that has the unit."
  @spec pack_question?(t()) :: boolean()
  def pack_question?(%__MODULE__{status: "seeking", last_attempt_outcome: "pack_offered"}), do: true
  def pack_question?(%__MODULE__{}), do: false

  @doc "Makes a search that stopped to ask a search again. Its job is the caller's (`Targets.start_seeking/1`)."
  @spec search_afresh_changeset(t()) :: Ecto.Changeset.t()
  def search_afresh_changeset(%__MODULE__{} = target) do
    change(target, status: "seeking", last_attempt_outcome: nil, next_attempt_at: nil)
  end

  @doc "Starts the stall window afresh; a download that still stalls opens it again."
  @spec restart_stall_window_changeset(t()) :: Ecto.Changeset.t()
  def restart_stall_window_changeset(%__MODULE__{} = target),
    do: change(target, stall_first_seen_at: nil)

  @doc "Terminal-failure transition, with the reason (`CancelReasons`)."
  def failed_changeset(target, reason) when is_binary(reason) do
    change(target,
      status: "failed",
      cancelled_at: DateTime.utc_now(:second),
      cancelled_reason: reason,
      next_attempt_at: nil
    )
  end

  @doc "User-driven cancellation of a specific target."
  def cancelled_changeset(target, reason) when is_binary(reason) do
    change(target,
      status: "cancelled",
      cancelled_at: DateTime.utc_now(:second),
      cancelled_reason: reason,
      next_attempt_at: nil
    )
  end
end
