defmodule MediaCentaur.Acquisition.Pursuits.LibraryReconciler do
  @moduledoc """
  What the library says about each active unit, read once per
  `Pursuits.Watcher` tick: its file has landed, or the release it waits on
  has finished arriving without it.

  ## A landed file

  The primary completion path is the PubSub-driven chain:

      Pipeline.Ingest.broadcast → Pursuits.InboundListener →
        Pursuits.IdentityVerifier (Oban) → Commands.Satisfy

  Every link in that chain is in-memory and best-effort. If any step
  drops the message (supervisor restart between broadcast and Oban
  insert, listener crash before `dispatch/1` runs, etc.) the pursuit is
  orphaned indefinitely — active, with the file it was chasing already
  on disk. It is also keyed entirely on TMDB id, so it never fires for a
  manual `prowlarr_query` grab.

  This pass closes both gaps, unit by unit:

    * A unit that names an episode lands on the library's own answer for
      that episode, `(tmdb_id, season, episode)`, and on nothing else
      (coverage by contents, ADR-058). That the release landed somewhere
      does not say this episode did.
    * A film, or the unit of a typed-query download, has no episode to
      ask about. It lands on its film's TMDB id, or on a library file of
      its release (`ReleaseFiles.library_file/2`).

  ## A release that finished without an episode

  A season pack can lack an episode it was taken for. Its other episodes
  land; that one would wait for ever. The release has failed for it when
  all of this holds:

    * the download client reports the download complete
      (`Target.last_queue_state`);
    * every video file the release put on disk is a library file
      (`ReleaseFiles.all_in_library?/2`), so nothing of it is still being
      imported, waiting in Review or waiting for episode mapping;
    * the unit's episode has no file in the library.

  These are facts, with no wait to time out. The verdict is saved as the
  target's `failure_reason`, with the pass it owes
  (`Watcher.save_owing_pass/2`); `Policy` and `Commands.FailTarget` then
  treat it as any failed release, and the episodes still waiting on it get
  one replacement search together. A release whose folder cannot be found
  from a library file gets no verdict.

  Worst-case latency for either half is one tick; the PubSub path remains
  the seconds-latency happy case for TMDB pursuits.
  """

  require MediaCentaur.Log, as: Log

  alias MediaCentaur.Acquisition.Pursuits
  alias MediaCentaur.Acquisition.Pursuits.Commands.Satisfy
  alias MediaCentaur.Acquisition.Pursuits.{Pursuit, ReleaseFiles, Unit, Watcher}
  alias MediaCentaur.Acquisition.Target
  alias MediaCentaur.Format
  alias MediaCentaur.Library

  @spec reconcile_active() :: :ok
  def reconcile_active do
    files = ReleaseFiles.load()

    Enum.each(Pursuits.list_active_units_with_context(), fn {pursuit, unit, target} ->
      case landed_file(pursuit, unit, target, files) do
        {:ok, path} -> satisfy(pursuit, unit, path)
        :not_found -> :ok
      end
    end)

    fail_finished(files)
  end

  defp satisfy(%Pursuit{} = pursuit, %Unit{} = unit, path) do
    Log.info(
      :acquisition,
      "library reconciler — file present, satisfying #{pursuit.title} (#{pursuit.id})"
    )

    Satisfy.execute(%{
      pursuit_id: pursuit.id,
      unit_ids: [unit.id],
      final_release_title: Path.basename(path)
    })
  end

  defp landed_file(pursuit, unit, target, files) do
    if episode_identity?(pursuit, unit) do
      # Coverage-by-contents (ADR-058): a unit with a canonical episode
      # identity is satisfied ONLY by the authoritative per-episode match.
      # A library file of its release witnesses "the release landed
      # somewhere", not "this episode landed": a pack delivering E1–E28
      # while the unit wants E29 would otherwise satisfy the unit with a
      # file it never contained.
      tmdb_match(pursuit, unit)
    else
      with :not_found <- tmdb_match(pursuit, unit) do
        ReleaseFiles.library_file(target, files)
      end
    end
  end

  # Read again: the units that have just landed are no longer active.
  defp fail_finished(files) do
    Pursuits.list_active_units_with_context()
    |> Enum.filter(fn {pursuit, unit, target} ->
      episode_identity?(pursuit, unit) and complete_at_client?(target) and
        tmdb_match(pursuit, unit) == :not_found
    end)
    |> Enum.group_by(fn {_pursuit, _unit, target} -> target.id end)
    |> Enum.each(fn {_target_id, [{pursuit, _unit, target} | _] = waiting} ->
      if ReleaseFiles.all_in_library?(target, files) do
        record_finished_without(pursuit, target, Enum.map(waiting, &elem(&1, 1)))
      end
    end)
  end

  # A failure already saved is `Policy`'s to act on.
  defp complete_at_client?(%Target{
         status: "acquired",
         failure_reason: nil,
         last_queue_state: "completed"
       }), do: true

  defp complete_at_client?(_target), do: false

  defp record_finished_without(%Pursuit{} = pursuit, %Target{} = target, units) do
    reason = "The download finished without #{missing(units)}."
    Log.info(:acquisition, "library reconciler — #{pursuit.title}: #{reason}")

    target
    |> Ecto.Changeset.change()
    |> Target.failure_changeset(reason)
    |> Watcher.save_owing_pass(pursuit.id)
  end

  defp missing(units) when length(units) > 3, do: "#{length(units)} of the episodes it was taken for"

  defp missing(units) do
    units
    |> Enum.sort_by(&{&1.season_number, &1.episode_number})
    |> Enum.map(&Format.episode_label(&1.season_number, &1.episode_number))
    |> sentence_list()
  end

  defp sentence_list([one]), do: one
  defp sentence_list(labels), do: "#{Enum.join(Enum.drop(labels, -1), ", ")} and #{List.last(labels)}"

  # A TMDB-tv unit carries a per-episode canonical identity; anything else
  # (movies, prowlarr_query packs) has no episode-level identity to verify
  # against, so it still relies on the coarse landing witnesses.
  defp episode_identity?(%Pursuit{tmdb_type: "tv"}, %Unit{season_number: season, episode_number: episode})
       when is_integer(season) and is_integer(episode), do: true

  defp episode_identity?(_pursuit, _unit), do: false

  # Episode identity lives on the unit (ADR-055 retirement): the
  # reconciler runs per (pursuit, unit, target), so multi-unit tmdb
  # pursuits get an authoritative per-episode match — previously this
  # read the parent's season/episode, which is nil on plan-created
  # pursuits (campaign risk #6 residual, now closed).
  defp tmdb_match(%Pursuit{tmdb_type: "tv", tmdb_id: tmdb_id}, %Unit{
         season_number: season,
         episode_number: episode
       })
       when is_binary(tmdb_id) and is_integer(season) and is_integer(episode) do
    Library.ExternalIds.find_present_episode(tmdb_id, season, episode)
  end

  defp tmdb_match(%Pursuit{tmdb_type: "movie", tmdb_id: tmdb_id}, _unit) when is_binary(tmdb_id) do
    Library.ExternalIds.find_present_movie(tmdb_id)
  end

  defp tmdb_match(_pursuit, _unit), do: :not_found
end
