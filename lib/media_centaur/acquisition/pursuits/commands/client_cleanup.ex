defmodule MediaCentaur.Acquisition.Pursuits.Commands.ClientCleanup do
  @moduledoc """
  Post-transaction removal of abandoned downloads from the download
  client — the shared tail of every command that withdraws intent from
  a release (`Cancel`, `FailTarget`, `PickTarget`).

  Removal tracks intent, never lifecycle (campaign
  pursuit-identity-and-lifecycle): when MC stops wanting a release,
  its download leaves the client in the same gesture, partial data
  included.

  **A download with a file in the library stays at the client.** Removal
  deletes the download's data, and a season pack can be withdrawn after
  some of its episodes landed: it failed part-way, it finished without an
  episode, or the download was cancelled while the rest still waited.
  `ReleaseFiles.in_library?/2` is the test. Such a download is the
  person's to remove, as any finished download is.

  Best-effort and driver-neutral via `Acquisition.cancel_download/1`:
  an unconfigured client or a failed call is logged and never blocks
  the command — the Other-downloads zone remains the safety net.
  Callers must invoke this *after* their Repo transaction commits
  (client I/O never belongs inside `Runner.run/3`).
  """

  require MediaCentaur.Log, as: Log

  alias MediaCentaur.Acquisition.Pursuits.ReleaseFiles
  alias MediaCentaur.Acquisition.Target

  @spec stop_downloads(String.t(), [Target.t()]) :: :ok
  def stop_downloads(title, targets) when is_list(targets) do
    case Enum.filter(targets, &is_binary(&1.torrent_hash)) do
      [] ->
        :ok

      downloads ->
        files = ReleaseFiles.load()
        Enum.each(downloads, &stop(title, &1, ReleaseFiles.in_library?(&1, files)))
    end
  end

  defp stop(title, %Target{torrent_hash: hash}, true) do
    Log.info(
      :acquisition,
      "left a download at the client, the library holds a file of it — " <>
        "#{title} (#{String.slice(hash, 0, 10)})"
    )
  end

  defp stop(title, %Target{torrent_hash: hash}, false) do
    case MediaCentaur.Acquisition.cancel_download(hash) do
      :ok ->
        Log.info(
          :acquisition,
          "removed abandoned download — #{title} (#{String.slice(hash, 0, 10)})"
        )

      {:error, reason} ->
        Log.warning(
          :acquisition,
          "could not remove an abandoned download — " <>
            "#{title} (#{String.slice(hash, 0, 10)}): #{inspect(reason)}"
        )
    end
  end
end
