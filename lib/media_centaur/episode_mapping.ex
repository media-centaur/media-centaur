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
      ShowReview,
      Spine,
      SpineNode,
      Models.GapFill,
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
  - `Placement` — a proposed `artifact → {season, episode}` link.
  - `Interpretation` — one model's full proposal: placements + confidence
    + rationale.

  ## Import asks here

  Every TV file import brings in is placed by `Engine.place/3`: it links
  to the episode its name claims when that episode is on the spine and
  nothing contradicts it (its length against the runtime, a title naming
  another episode), and waits in the queue otherwise
  (`Pipeline.Stages.FetchMetadata`, ADR-085). No caller links a file on
  its name alone.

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
    interpretation ever needs the engine's arbitration. (Pursuit **completion**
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
  alias MediaCentaur.EpisodeMapping.{AwaitingFile, ShowReview, Spine}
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

  @doc "Dismissed files the library has not linked, most recently dismissed first."
  @spec list_dismissed() :: [AwaitingFile.t()]
  def list_dismissed do
    Repo.all(
      from f in AwaitingFile,
        where:
          f.status == :dismissed and
            f.file_path not in subquery(Library.Files.linked_paths_subquery()),
        order_by: [desc: f.updated_at]
    )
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

  # The queue's members: pending rows whose file the library has not
  # linked. A linked file is placed, however it got there; confirm deletes
  # the row of a file it links.
  defp awaiting do
    from f in AwaitingFile,
      where:
        f.status == :pending and
          f.file_path not in subquery(Library.Files.linked_paths_subquery())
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
    present_keys = if series, do: Library.ExternalIds.present_episode_keys(series.id), else: MapSet.new()

    ShowReview.assemble(
      %{
        tmdb_id: tmdb_id,
        series_title: series_title(series, awaiting),
        tv_series_id: series && series.id,
        awaiting_files: awaiting,
        spine: Spine.assemble(tmdb_id, present_keys),
        durations: durations_by_path(awaiting)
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
    targets = Map.new(recommended.placements, &{&1.artifact_id, {&1.season, &1.episode}})
    confirm(review, targets)
  end

  @doc """
  Links the chosen files to their canonical episodes and resolves their
  awaiting records. `targets` maps an awaiting-file id to a
  `{season, episode}` canonical node — supporting per-file override and
  partial-accept (omit a file to leave it pending).

  A confirmed mapping **materializes the real TMDB episode** (creating the
  season/episode row from the spine title when the library hadn't imported
  it yet) and links the file — it never fabricates a phantom season. Each
  file is linked independently, so a single failure doesn't roll back the
  others (matching partial-accept semantics).
  """
  @spec confirm(ShowReview.t(), %{Ecto.UUID.t() => {integer(), integer()}}) ::
          {:ok, %{linked: non_neg_integer(), failed: non_neg_integer()}}
          | {:error, :series_not_in_library}
  def confirm(%ShowReview{tv_series_id: nil}, _targets), do: {:error, :series_not_in_library}

  def confirm(%ShowReview{} = review, targets) do
    awaiting_by_id = Map.new(review.awaiting_files, &{&1.id, &1})
    title_by_node = Map.new(review.spine, &{{&1.season, &1.episode}, &1.title})

    results =
      Enum.map(targets, fn {awaiting_id, {season, episode}} ->
        link_one(
          review.tv_series_id,
          awaiting_by_id[awaiting_id],
          season,
          episode,
          title_by_node[{season, episode}]
        )
      end)

    linked = Enum.count(results, &(&1 == :ok))
    {:ok, %{linked: linked, failed: length(results) - linked}}
  end

  defp link_one(_tv_series_id, nil, season, episode, _title) do
    Log.warning(
      :pipeline,
      "episode mapping — no awaiting file for #{Format.episode_label(season, episode)}; skipped"
    )

    :error
  end

  defp link_one(tv_series_id, %AwaitingFile{} = file, season, episode_number, title) do
    with {:ok, episode} <- ensure_episode(tv_series_id, season, episode_number, title),
         {:ok, playable_item_id} <- ensure_episode_playable_item(episode),
         {:ok, _watched} <-
           Library.Files.link(%{
             file_path: file.file_path,
             media_dir: file.media_dir,
             playable_item_id: playable_item_id
           }),
         {:ok, _deleted} <- file |> Repo.delete() |> broadcast() do
      :ok
    else
      {:error, reason} ->
        Log.warning(
          :pipeline,
          "episode mapping — could not link #{Path.basename(file.file_path)} as " <>
            "#{Format.episode_label(season, episode_number)}: #{inspect(reason)}"
        )

        :error
    end
  end

  defp ensure_episode(tv_series_id, season_number, episode_number, title) do
    with {:ok, season} <-
           Library.Seasons.find_or_create(%{
             tv_series_id: tv_series_id,
             season_number: season_number,
             name: "Season #{season_number}"
           }) do
      case Library.Episodes.find_by_season_episode(tv_series_id, season_number, episode_number) do
        nil ->
          Library.Episodes.create(%{
            season_id: season.id,
            episode_number: episode_number,
            name: title
          })

        episode ->
          {:ok, episode}
      end
    end
  end

  defp ensure_episode_playable_item(episode) do
    case Library.PlayableItems.create(%{
           container_type: :episode,
           container_id: episode.id,
           position: episode.episode_number || 1
         }) do
      {:ok, item} ->
        {:ok, item.id}

      {:error, %Ecto.Changeset{}} ->
        case Library.PlayableItems.list_for(:episode, episode.id) do
          [item | _] -> {:ok, item.id}
          [] -> {:error, :playable_item_missing}
        end
    end
  end
end
