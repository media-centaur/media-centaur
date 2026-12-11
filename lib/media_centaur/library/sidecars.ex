defmodule MediaCentaur.Library.Sidecars do
  @moduledoc """
  Keeps linked files' sidecar subtitle records matching the sidecars on
  disk after import, and announces the titles whose records changed.

  Import records a file's tracks once, when it is linked
  (`Library.Inbound`). A sidecar is a separate file: a subtitle fetcher
  writes it minutes or days later, a user drops one in by hand, either
  deletes one. The watcher reports those moments — a sidecar event in a
  directory, and every scan — and this module turns each into
  `Subtitles.refresh_sidecars/1` over the linked files concerned, then an
  `EntitiesChanged` for the titles that changed, which rebuilds their
  detail rows.
  """

  alias MediaCentaur.Library.Files
  alias MediaCentaur.Library.Helpers
  alias MediaCentaur.Subtitles

  @doc "Refreshes the linked files that sit directly in any of `directories`."
  @spec refresh_directories([String.t()]) :: :ok
  def refresh_directories(directories) when is_list(directories) do
    directories |> Files.list_in_directories() |> refresh()
  end

  @doc "Refreshes every linked file of `media_dir`."
  @spec refresh_media_dir(String.t()) :: :ok
  def refresh_media_dir(media_dir) when is_binary(media_dir) do
    media_dir |> Files.list_by_media_dir() |> refresh()
  end

  defp refresh(files) do
    changed_ids = files |> Subtitles.refresh_sidecars() |> MapSet.new()

    files
    |> Enum.filter(&MapSet.member?(changed_ids, &1.id))
    |> Enum.map(&Files.top_level_entity_id/1)
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
    |> Helpers.broadcast_entities_changed()
  end
end
