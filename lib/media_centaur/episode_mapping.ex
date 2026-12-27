defmodule MediaCentaur.EpisodeMapping do
  use Boundary,
    deps: [MediaCentaur.Library, MediaCentaur.TMDB],
    exports: [
      Artifact,
      AwaitingFile,
      Engine,
      Interpretation,
      Model,
      Placement,
      Resolution,
      Runtime,
      ShowReview,
      Spine,
      SpineNode,
      Models.GapFill,
      Models.PartTitles,
      Models.Shift,
      Models.TitleMatch,
      Models.YearMatch
    ]

  @moduledoc """
  Decides which episode on TMDB's list a file of a known series is.

  It places **artifacts** (files, and later release candidates) on a
  show's **canonical episode spine** (TMDB numbering) — the engine behind
  cour-aware ingest. The design history is in git under the removed
  campaign file `campaigns/reconciliation-engine.md` (ADR-042).

  The system must never fabricate canonical structure to fit an artifact's
  self-description (a file labelled `S02E01` for a single-season show must
  not mint a phantom Season 2). Instead, plural **interpretation models**
  (`EpisodeMapping.Model`) propose how a batch maps onto the spine —
  `Models.GapFill` is the reliable floor; title/absolute/offset models
  corroborate — each yielding `Interpretation`s with a confidence and a
  human-readable rationale. Agreement collapses to a high-confidence
  proposal; disagreement surfaces as alternatives the user arbitrates.

  ## Vocabulary

  - `SpineNode` — one canonical `{season, episode}` position; `present?`
    marks what the library already has, so the *gap* is what a batch
    reconciles against.
  - `Artifact` — a file with **claims** (`claimed_season/episode/title`):
    evidence, not truth.
  - `Placement` — a proposed `artifact → position` link. A **position** is
    an episode range, `{season, first, count}`; one episode is a range of
    one.
  - `Interpretation` — one model's full proposal: placements + confidence
    + rationale.

  ## Import asks here

  Every TV file import brings in is placed by `Engine.place/3`: it links
  to the episodes its name claims (one, or every episode of a range) when
  they are on the spine and nothing contradicts them (its length against the runtime, a title naming
  another episode), and waits in the queue otherwise
  (`Pipeline.Stages.FetchMetadata`, ADR-086). No caller links a file on
  its name alone.

  ## Links are judged again

  A link import made can turn out wrong once the rest of a release
  arrives: a season numbered one later than TMDB's list looks placed
  file by file. `rejudge/1` judges the links the names made, after every
  link and at boot, and puts a link that does not hold up in the queue
  as a pending row while the file stays linked. Confirming moves it;
  dismissing keeps it. So a queue row is one of four things, told apart
  by its status and whether the library has the file linked: waiting to
  be placed, dismissed, a flagged link, or a kept link.

  ## Pure core vs. persistence

  The engine + models are **pure** (`Engine`, `Models.*`) — they read an
  assembled spine + artifacts and never touch I/O. This module is the
  context root and owns the one piece of durable state: the
  **awaiting-file queue** (`AwaitingFile`). A confirmed mapping is just a
  library `WatchedFile` link (a `present?` spine node), so there is no
  separate "placement" or "pin" table — proposals are re-derived each run
  (deriver model, ADR-057). The impure spine assembly (TMDB fetch +
  library present-set) and the confirm-writes-links path arrive with the
  review surface.

  ## Deferred / known follow-ups

  Recorded here at campaign close (2026-06-25) so they survive the campaign
  file's removal. None is active work; each is conditional.

  - **Acquisition vocabulary convergence — deferred (conditional).**
    Re-expressing the shipped cour-acquisition pieces
    (`Acquisition.CoverageGuard`/`CourCoverage`/`CourSegmentation`/
    `Planner.Option.offer_only`) as `EpisodeMapping.Model`s over this
    vocabulary was scoped out: pack coverage is *deterministic* (nothing to
    arbitrate), and `Engine.merge/2` keeps only the first placement per
    artifact (1:1), so a range-claim pack can't ride through as one artifact.
    Revisit only if a *second, genuinely disagreeing* acquisition
    interpretation ever needs the engine's arbitration. Since 2026-12-16
    a single-episode candidate does ask the engine: `Search.Assessment`'s
    numbering gate calls `Engine.place/3` (ADR-086, amended). Packs stay
    with `Search.ReleaseCoverage`. (Pursuit **completion**
    already reads canonical presence via `LibraryReconciler` + ADR-058;
    guarded by `acquisition/pursuits/episode_mapping_completion_test.exs`.)
  - **Relink-on-move convergence — declined (no-op).** A moved file's
    placement is already known; `Library.MoveMatcher` re-points it by content
    identity (relpath + size), which beats re-interpreting claims.
  - **Stale `AwaitingFile` on a moved/deleted *diverted* file — known
    limitation.** The queue keys on `file_path` and only *linked* files get
    re-pointed, so moving/deleting an unconfirmed diverted file leaves a
    phantom `/episode-mapping` entry at the gone path (the file re-diverts at its
    new path). Cheap fix if it bites: prune awaiting rows whose `file_path`
    is absent from the watcher's present-set, on scan. Not built (speculative).
  - **Absolute-number model not built** — `GapFill` + `TitleMatch` cover the
    Sample Title Gm case; add an absolute-number `Model` when a release surfaces an
    extracted absolute episode number.
  - **Confirm materializes a thin episode row** (name from the spine title
    only); a later metadata/deriver pass can enrich it.
  """

  import Ecto.Query, only: [from: 2]

  require MediaCentaur.Log, as: Log
  alias MediaCentaur.Format
  alias MediaCentaur.Library
  alias MediaCentaur.EpisodeMapping.{Artifact, AwaitingFile, Engine, Placement, ShowReview, Spine}
  alias MediaCentaur.Parser
  alias MediaCentaur.TMDB
  alias MediaCentaur.Repo
  alias MediaCentaur.Topics

  @doc "Subscribes the caller to awaiting-queue changes (the review surface)."
  @spec subscribe() :: :ok | {:error, term()}
  def subscribe do
    Topics.subscribe(Topics.episode_mapping_updates())
  end

  defp broadcast(result) do
    with {:ok, _} <- result do
      Topics.publish(
        Topics.episode_mapping_updates(),
        {:episode_mapping_updated}
      )
    end

    result
  end

  @doc """
  Parks a file diverted out of ingest (its parsed season isn't in TMDB's
  season list) into the awaiting-mapping queue. Idempotent on `file_path` —
  re-discovering the same file updates its claims rather than duplicating.
  """
  @spec divert(map()) :: {:ok, AwaitingFile.t()} | {:error, Ecto.Changeset.t()}
  def divert(attrs) do
    broadcast(
      case file_path(attrs) do
        nil -> Repo.insert(AwaitingFile.changeset(%AwaitingFile{}, attrs))
        path -> upsert_awaiting(path, attrs)
      end
    )
  end

  defp upsert_awaiting(path, attrs) do
    case Repo.get_by(AwaitingFile, file_path: path) do
      nil -> Repo.insert(AwaitingFile.changeset(%AwaitingFile{}, attrs))
      existing -> Repo.update(AwaitingFile.changeset(existing, attrs))
    end
  end

  defp file_path(attrs), do: attrs[:file_path] || attrs["file_path"]

  @doc """
  True when `file_path` has a row in the awaiting queue, whatever its
  status: its identity is settled and its position is a person's to
  decide, or was dismissed by one. `Pipeline.Discovery` reads this to
  leave the file alone — searching it again could only send it to Review.
  """
  @spec awaiting?(String.t()) :: boolean()
  def awaiting?(file_path) when is_binary(file_path) do
    Repo.exists?(from f in AwaitingFile, where: f.file_path == ^file_path)
  end

  @doc """
  Drops the rows for `file_paths` — the files are no longer library
  content, so there is no position left to decide. Status-blind: a
  dismissed row would otherwise outlive its file. Called by
  `EpisodeMapping.FileEventHandler` on `{:files_removed, paths}`.
  Returns `{:ok, count}`.
  """
  @spec drop_awaiting_files([String.t()]) :: {:ok, non_neg_integer()}
  def drop_awaiting_files([]), do: {:ok, 0}

  def drop_awaiting_files(file_paths) when is_list(file_paths) do
    {count, _} = Repo.delete_all(from f in AwaitingFile, where: f.file_path in ^file_paths)
    if count > 0, do: broadcast({:ok, count})
    {:ok, count}
  end

  @doc """
  Judges the links of a show's episode files (or of every show, `:all`)
  against TMDB's episode list, and makes the queue agree with the
  verdict.

  Only a link the file's name made is judged: a file linked somewhere
  other than its name claims was placed by a person or by a confirmed
  mapping. A link that does not hold up (`Engine.flagged/3`) gets a
  pending row, unless a person has kept it (a dismissed row). The file
  stays linked and playable. A pending or dismissed row of a linked file
  that nothing contradicts is removed: the file was parked once and
  linked since.

  One link is re-made instead of judged: a file whose name states an
  episode range, linked to the range's first episode alone. Import made
  that link before it read ranges, and import's own rule
  (`Engine.place/3`) decides it again: the file is moved onto the range,
  with what was watched, or flagged when the engine would not link the
  range. One a person has a row for is left to them.

  Reads the seasons the TMDB store already holds and never asks TMDB, so
  it is cheap enough to run after every link (`FileEventHandler`) and
  for the whole library at boot (`MediaCentaur.BootHeal`).
  """
  @spec rejudge(integer() | String.t() | :all) :: %{
          flagged: non_neg_integer(),
          cleared: non_neg_integer()
        }
  def rejudge(scope) do
    opts = if scope == :all, do: [], else: [tmdb_id: scope]

    totals =
      opts
      |> Library.Files.list_episode_files()
      |> Enum.group_by(&String.to_integer(&1.tmdb_id))
      |> Enum.map(fn {tmdb_id, files} -> rejudge_show(tmdb_id, files) end)
      |> Enum.reduce(%{flagged: 0, cleared: 0}, fn counts, totals ->
        Map.merge(totals, counts, fn _key, left, right -> left + right end)
      end)

    if totals.flagged > 0 or totals.cleared > 0, do: broadcast({:ok, totals})
    totals
  end

  @doc """
  `rejudge/1` for the show the file at `file_path` belongs to: the show
  it is linked under, or the one it waits in the queue for. Nothing for
  a file that is neither (a movie, an unknown path).
  """
  @spec rejudge_for_file(String.t()) :: :ok
  def rejudge_for_file(file_path) when is_binary(file_path) do
    linked = Enum.find(Library.Files.list_episode_files(file_path: file_path), & &1)
    waiting = Repo.get_by(AwaitingFile, file_path: file_path)

    case {linked, waiting} do
      {%{tmdb_id: tmdb_id}, _row} -> rejudge(tmdb_id)
      {nil, %AwaitingFile{tmdb_id: tmdb_id}} -> rejudge(tmdb_id)
      {nil, nil} -> :ok
    end

    :ok
  end

  defp rejudge_show(tmdb_id, files) do
    rows = Repo.all(from f in AwaitingFile, where: f.tmdb_id == ^tmdb_id)
    row_by_path = Map.new(rows, &{&1.file_path, &1})

    seasons = TMDB.Store.seasons(tmdb_id)
    spine = Enum.flat_map(seasons, &Spine.season_nodes(&1.season_number, &1.payload, MapSet.new()))
    season_count = Enum.count(seasons, &(&1.season_number != 0))

    # Links from before import read ranges come first: one that is re-made
    # is where its name puts it afterwards, and is judged like any other.
    {files, before_ranges} = remake_range_links(tmdb_id, files, spine, season_count, row_by_path)
    linked_paths = MapSet.new(files, & &1.file_path)

    judged = for file <- files, artifact = name_linked(file, season_count), do: {file, artifact}

    # Files waiting unlinked are evidence for the files beside them.
    unlinked =
      Enum.filter(rows, &(&1.status == :pending and not MapSet.member?(linked_paths, &1.file_path)))

    durations = durations_by_path(unlinked)

    waiting =
      for row <- unlinked,
          do: %{Artifact.from_awaiting(row, durations[row.file_path]) | id: row.file_path}

    flagged =
      spine
      |> Engine.flagged(Enum.map(judged, &elem(&1, 1)) ++ waiting, season_count)
      |> MapSet.union(MapSet.new(before_ranges, fn {file, _artifact} -> file.file_path end))

    to_flag =
      for {file, artifact} <- judged ++ before_ranges,
          MapSet.member?(flagged, file.file_path),
          not Map.has_key?(row_by_path, file.file_path),
          do: {file, artifact}

    to_clear =
      for row <- rows,
          MapSet.member?(linked_paths, row.file_path),
          not MapSet.member?(flagged, row.file_path),
          do: row.id

    Enum.each(to_flag, fn {file, artifact} -> flag(tmdb_id, file, artifact) end)
    Repo.delete_all(from f in AwaitingFile, where: f.id in ^to_clear)

    %{flagged: length(to_flag), cleared: length(to_clear)}
  end

  # A file whose name states an episode range, linked to the range's first
  # episode alone: the link import made before it read ranges. It is
  # re-made by import's own rule (`Engine.place/3`), so an existing library
  # ends up as a fresh import of the same files would.
  #
  # Returns the show's files as they are linked afterwards, and the links
  # that were not re-made: the engine would not link the range (the file's
  # length is one episode's), or a person has a row for the file (kept, or
  # waiting). Those are the queue's, as a link that does not hold up is.
  defp remake_range_links(tmdb_id, files, spine, season_count, row_by_path) do
    before_ranges = for file <- files, artifact = before_ranges(file, season_count), do: {file, artifact}

    remakes =
      for {file, artifact} <- before_ranges,
          not Map.has_key?(row_by_path, file.file_path),
          {:link, {_season, _first, count} = position} when count > 1 <-
            [Engine.place(spine, artifact, season_count)],
          do: {file, position}

    remade =
      case remakes do
        [] ->
          []

        [{%{tv_series_id: tv_series_id}, _position} | _] ->
          results = place_files(%{tmdb_id: tmdb_id, tv_series_id: tv_series_id}, remakes)
          for {:ok, {file, position}} <- Enum.zip(results, remakes), do: remade(file, position)
      end

    files = if remade == [], do: files, else: Library.Files.list_episode_files(tmdb_id: tmdb_id)
    {files, Enum.reject(before_ranges, fn {file, _artifact} -> file.file_path in remade end)}
  end

  defp remade(file, position) do
    Log.info(
      :pipeline,
      "episode mapping — #{Path.basename(file.file_path)} is linked as #{label(position)} now " <>
        "(it was #{label(position(file))}): its name states the range"
    )

    file.file_path
  end

  # The artifact of a file linked to the first episode alone of the range
  # its name states, or nil for any other file.
  defp before_ranges(file, season_count) do
    artifact = file.file_path |> Parser.parse() |> Artifact.from_name(file.duration_seconds)
    claimed_season = artifact.claimed_season || Parser.implied_season(season_count)

    if Artifact.episode_count(artifact) > 1 and
         {claimed_season, artifact.claimed_episode, 1} == position(file),
       do: %{artifact | id: file.file_path}
  end

  # The artifact of a file linked where its name puts it, or nil for a
  # file linked anywhere else: other episodes, or more or fewer of them.
  defp name_linked(file, season_count) do
    artifact = file.file_path |> Parser.parse() |> Artifact.from_name(file.duration_seconds)
    claimed_season = artifact.claimed_season || Parser.implied_season(season_count)

    if {claimed_season, artifact.claimed_episode, Artifact.episode_count(artifact)} == position(file),
      do: artifact
  end

  # Where the library has a file now.
  defp position(file), do: {file.season_number, file.episode_number, file.episode_count}

  defp label({season, first, count}), do: Format.episode_range_label(season, first, count)

  defp flag(tmdb_id, file, artifact) do
    Repo.insert!(
      AwaitingFile.changeset(%AwaitingFile{}, %{
        file_path: file.file_path,
        media_dir: file.media_dir,
        tmdb_id: tmdb_id,
        series_title: file.series_name,
        claimed_season: artifact.claimed_season,
        claimed_episode: artifact.claimed_episode,
        claimed_title: artifact.claimed_title,
        claimed_year: artifact.claimed_year
      })
    )

    Log.info(
      :pipeline,
      "episode mapping — flagged the link of #{Path.basename(file.file_path)} " <>
        "(#{label(position(file))}) for review"
    )
  end

  @doc "All files still awaiting a mapping decision, oldest first."
  @spec list_awaiting() :: [AwaitingFile.t()]
  def list_awaiting do
    Repo.all(from f in awaiting(), order_by: [asc: f.inserted_at])
  end

  @doc "Number of files still awaiting a mapping decision."
  @spec count_awaiting() :: non_neg_integer()
  def count_awaiting do
    Repo.aggregate(awaiting(), :count)
  end

  @doc """
  Dismissed files, most recently dismissed first: files a person chose
  not to map, and links a person chose to keep (`rejudge/1` does not
  flag those again).
  """
  @spec list_dismissed() :: [AwaitingFile.t()]
  def list_dismissed do
    Repo.all(from f in members(:dismissed), order_by: [desc: f.updated_at])
  end

  @doc """
  Undoes a dismissal: the file awaits a mapping decision again.
  `{:error, changeset}` for a file that is not dismissed.
  """
  @spec restore_awaiting(Ecto.UUID.t()) ::
          {:ok, AwaitingFile.t()} | {:error, :not_found | Ecto.Changeset.t()}
  def restore_awaiting(id) do
    case Repo.get(AwaitingFile, id) do
      nil -> {:error, :not_found}
      file -> file |> AwaitingFile.restore_changeset() |> Repo.update() |> broadcast()
    end
  end

  @doc "Files still awaiting a mapping decision for one show (by series TMDB id)."
  @spec awaiting_for_tmdb(integer()) :: [AwaitingFile.t()]
  def awaiting_for_tmdb(tmdb_id) do
    Repo.all(
      from f in awaiting(),
        where: f.tmdb_id == ^tmdb_id,
        order_by: [asc: f.claimed_season, asc: f.claimed_episode]
    )
  end

  # The queue's members: pending rows.
  defp awaiting, do: members(:pending)

  # Rows of one status that still concern this queue. A row of a file the
  # library has not linked waits to be placed (or was dismissed). A row
  # of a file linked under the row's own show is about that link: flagged
  # by `rejudge/1` while pending, kept by a person once dismissed. A row
  # of a file linked anywhere else (matched again as a movie or another
  # show) is left out: that file is placed, however it got there.
  defp members(status) do
    from f in AwaitingFile,
      left_join: link in subquery(Library.Files.episode_links_query()),
      on: link.file_path == f.file_path and link.tmdb_id == f.tmdb_id,
      where:
        f.status == ^status and
          (not is_nil(link.file_path) or
             f.file_path not in subquery(Library.Files.linked_paths_subquery()))
  end

  @doc "Marks an awaiting file dismissed (the user opted not to map it)."
  @spec dismiss_awaiting(AwaitingFile.t() | Ecto.UUID.t()) ::
          {:ok, AwaitingFile.t()} | {:error, Ecto.Changeset.t()}
  def dismiss_awaiting(file_or_id), do: set_status(file_or_id, :dismissed)

  defp set_status(%AwaitingFile{} = file, status) do
    file |> AwaitingFile.changeset(%{status: status}) |> Repo.update() |> broadcast()
  end

  defp set_status(id, status) when is_binary(id) do
    set_status(Repo.get!(AwaitingFile, id), status)
  end

  @doc """
  Assembles the full read model for one show's mapping review: loads the
  awaiting files, resolves the library series (for the present-set),
  assembles the TMDB spine, and runs the engine. Returns a `ShowReview`.

  `opts[:pinned]` (a list of `Placement`) is threaded into the engine for
  in-session partial-accept — models re-propose around those nodes.
  """
  @spec resolve_show(integer(), keyword()) :: ShowReview.t()
  def resolve_show(tmdb_id, opts \\ []) do
    awaiting = awaiting_for_tmdb(tmdb_id)
    series = Library.ExternalIds.find_by_external_id(:tv_series, to_string(tmdb_id))
    episode_files = Library.Files.list_episode_files(tmdb_id: tmdb_id)

    # A node held only by a file in the queue is free: that file is the
    # one being placed.
    id_by_path = Map.new(awaiting, &{&1.file_path, &1.id})
    {queued, settled} = Enum.split_with(episode_files, &Map.has_key?(id_by_path, &1.file_path))
    present_keys = settled |> Enum.flat_map(&Placement.covered(position(&1))) |> MapSet.new()
    linked = Map.new(queued, &{id_by_path[&1.file_path], position(&1)})

    ShowReview.assemble(
      %{
        tmdb_id: tmdb_id,
        series_title: series_title(series, awaiting),
        tv_series_id: series && series.id,
        awaiting_files: awaiting,
        spine: Spine.assemble(tmdb_id, present_keys),
        durations: durations_by_path(awaiting),
        linked: linked
      },
      Keyword.take(opts, [:pinned])
    )
  end

  # Each file's playing time from its probe result (`Library.FileMediaInfo`),
  # by path. Derived, not stored on the queue row (ADR-057).
  defp durations_by_path(awaiting) do
    awaiting
    |> Enum.map(& &1.file_path)
    |> Library.MediaInfo.by_paths()
    |> Map.new(fn {path, info} -> {path, info.duration_seconds} end)
  end

  defp series_title(nil, [%AwaitingFile{series_title: title} | _]), do: title
  defp series_title(nil, _awaiting), do: nil
  defp series_title(series, _awaiting), do: series.name

  @doc """
  Confirms the engine's recommended mapping for a show — the one-click
  "looks right" path. Equivalent to `confirm/2` with the recommended
  placements as targets.
  """
  @spec confirm_recommended(ShowReview.t()) ::
          {:ok, %{linked: non_neg_integer(), failed: non_neg_integer()}}
          | {:error, :series_not_in_library}
  def confirm_recommended(%ShowReview{tv_series_id: nil}), do: {:error, :series_not_in_library}

  def confirm_recommended(%ShowReview{resolution: %{recommended: nil}}),
    do: {:ok, %{linked: 0, failed: 0}}

  def confirm_recommended(%ShowReview{resolution: %{recommended: recommended}} = review) do
    targets = Map.new(recommended.placements, &{&1.artifact_id, Placement.position(&1)})
    confirm(review, targets)
  end

  @doc """
  Links the chosen files to their canonical episodes and resolves their
  awaiting records. `targets` maps an awaiting-file id to the position it
  goes to (`t:Placement.position/0`) — supporting per-file override and
  partial-accept (omit a file to leave it pending).

  A file the library already has linked (a flagged link, `rejudge/1`) is
  moved to the chosen episode, and an episode the batch leaves with no
  file is removed. A moved file that was its episode's only file takes
  that episode's watch progress with it, for every profile
  (`Library.ProgressRecords.follow_moves/1`). Chosen where it already is, it is kept and not
  flagged again.

  A confirmed mapping **materializes the real TMDB episodes** (creating the
  season row, and a row for each covered episode with the details the TMDB
  store holds, when the library hadn't imported them yet) and links the
  file — it never fabricates a phantom season. Each
  file is linked independently, so a single failure doesn't roll back the
  others (matching partial-accept semantics).
  """
  @spec confirm(ShowReview.t(), %{Ecto.UUID.t() => Placement.position()}) ::
          {:ok, %{linked: non_neg_integer(), failed: non_neg_integer()}}
          | {:error, :series_not_in_library}
  def confirm(%ShowReview{tv_series_id: nil}, _targets), do: {:error, :series_not_in_library}

  def confirm(%ShowReview{} = review, targets) do
    awaiting_by_id = Map.new(review.awaiting_files, &{&1.id, &1})

    # A linked file confirmed where it is now is kept; every other one is
    # linked, or moved, to the position chosen for it.
    {kept, placed} = Enum.split_with(targets, fn {id, position} -> review.linked[id] == position end)

    kept_results = for {id, _position} <- kept, do: keep(awaiting_by_id[id])

    {known, unknown} =
      Enum.split_with(placed, fn {id, _position} -> Map.has_key?(awaiting_by_id, id) end)

    for {_id, position} <- unknown do
      Log.warning(:pipeline, "episode mapping — no awaiting file for #{label(position)}; skipped")
    end

    placed_results =
      review
      |> place_files(for({id, position} <- known, do: {awaiting_by_id[id], position}))
      |> Enum.zip(known)
      |> Enum.map(fn
        {:ok, {id, _position}} -> resolve_row(awaiting_by_id[id])
        {:error, _placement} -> :error
      end)

    results = kept_results ++ placed_results ++ Enum.map(unknown, fn _placement -> :error end)
    linked = Enum.count(results, &(&1 == :ok))
    {:ok, %{linked: linked, failed: length(results) - linked}}
  end

  # Links each file to its position, in order, and returns `:ok` or
  # `:error` for each. The one place a file is put on an episode range
  # outside import: `confirm/2` and `rejudge/1`'s re-made links.
  #
  # A file the library already has linked elsewhere is moved. Progress
  # belongs to what was watched: a moved file that was its episode's only
  # file takes that episode's progress to where it is now. An episode the
  # batch leaves with no file is removed once the whole batch has moved.
  defp place_files(%{tmdb_id: _, tv_series_id: _} = show, placements) do
    paths = for {file, _position} <- placements, do: file.file_path
    source_by_path = item_by_path(paths)
    left_behind = Map.values(source_by_path)
    sole_files = sole_file_items(left_behind)

    results = for {file, position} <- placements, do: link_one(show, file, position)

    destination_by_path = item_by_path(paths)

    Library.ProgressRecords.follow_moves(
      for {path, source} <- source_by_path,
          MapSet.member?(sole_files, source),
          destination = destination_by_path[path],
          destination != source,
          do: {source, destination}
    )

    Library.Deletion.prune_emptied_episodes(
      for {path, source} <- source_by_path, destination_by_path[path] != source, do: source
    )

    results
  end

  defp item_by_path(file_paths) do
    file_paths |> Library.Files.list_by_paths() |> Map.new(&{&1.file_path, &1.playable_item_id})
  end

  # The items, of those given, that hold exactly one file.
  defp sole_file_items(playable_item_ids) do
    for {id, [_only]} <- Library.Files.list_by_playable_items(playable_item_ids),
        into: MapSet.new(),
        do: id
  end

  # A linked file confirmed where it is: the person's answer is that the
  # link is right, which is what dismissing it records.
  defp keep(%AwaitingFile{} = file) do
    case dismiss_awaiting(file) do
      {:ok, _kept} -> :ok
      {:error, _changeset} -> :error
    end
  end

  # The row of a file that has been placed is done with.
  defp resolve_row(%AwaitingFile{} = file) do
    file
    |> Repo.delete()
    |> broadcast()
    |> case do
      {:ok, _deleted} -> :ok
      {:error, _reason} -> :error
    end
  end

  defp link_one(show, %{file_path: file_path, media_dir: media_dir}, {_season, _first, count} = position) do
    with {:ok, first_episode} <- ensure_episodes(show, position),
         {:ok, playable_item} <- Library.PlayableItems.find_or_create_for_range(first_episode, count),
         {:ok, _watched} <-
           Library.Files.link(%{
             file_path: file_path,
             media_dir: media_dir,
             playable_item_id: playable_item.id
           }) do
      :ok
    else
      {:error, reason} ->
        Log.warning(
          :pipeline,
          "episode mapping — could not link #{Path.basename(file_path)} as " <>
            "#{label(position)}: #{inspect(reason)}"
        )

        :error
    end
  end

  # A row for every episode of the position, with the details the stored
  # season gives it. Returns the first.
  defp ensure_episodes(show, {season_number, first, count}) do
    payload =
      case TMDB.Store.get_season(show.tmdb_id, season_number) do
        %{payload: %{} = payload} -> payload
        _not_stored -> %{}
      end

    with {:ok, season} <-
           Library.Seasons.find_or_create(%{
             tv_series_id: show.tv_series_id,
             season_number: season_number,
             name: "Season #{season_number}",
             episode_list: TMDB.Mapper.episode_list(payload)
           }),
         {:ok, first_episode} <- ensure_episode(season, payload, first) do
      Enum.reduce_while((first + 1)..(first + count - 1)//1, {:ok, first_episode}, fn number, result ->
        case ensure_episode(season, payload, number) do
          {:ok, _episode} -> {:cont, result}
          {:error, _reason} = error -> {:halt, error}
        end
      end)
    end
  end

  defp ensure_episode(season, payload, number) do
    payload
    |> TMDB.Mapper.episode_attrs(number)
    |> Map.put(:season_id, season.id)
    |> Library.Episodes.find_or_create()
  end
end
