defmodule MediaCentaur.Acquisition.Pursuits.ReleaseFiles do
  @moduledoc """
  Which library files are a target's release, and where the release sits on
  disk, read from the paths the library holds.

  A release is tied to its files in two ways, tried in this order:

    1. **Content path**: the download's `content_path`, captured on the
       `Target` by `Pursuits.Observations`. The pipeline carries this path
       unchanged into the library, so a library file at it or under it is
       the release's.
    2. **Release name**: the normalized release name (`Target.release_title`,
       and the name of the possibly stale `content_path`) against **every
       path segment** of the library's files, not just the file name. A
       pack imports its episodes under a folder named after the release,
       and that folder is an ancestor of every episode's path. This is the
       only tie when the client reports paths this host cannot see (a
       download client in Docker), and it is the same normalization
       `QueueMatcher` pairs a download by. An exact match only: release
       names are long and specific, so they do not collide with ordinary
       folders.

  The matched content path or path segment is the release's **root**: the
  folder a pack was unpacked into, or the one file of a single release.

  `load/0` reads the library's paths once for a whole pass; every other
  function is a lookup against that reading. `all_in_library?/2` also reads
  the root from the disk (`Watcher.content_files/1`).
  """

  alias MediaCentaur.Acquisition.Pursuits.Identity
  alias MediaCentaur.Acquisition.Target
  alias MediaCentaur.Library
  alias MediaCentaur.Watcher

  @enforce_keys [:watched, :linked, :roots]
  defstruct [:watched, :linked, :roots]

  @typedoc """
  `watched`: the files linked to a film or an episode. `linked`: those and
  the files linked as extras. `roots`: the normalized form of every path
  segment of a watched file, with the path up to that segment and the file
  it was found on.
  """
  @type t :: %__MODULE__{
          watched: MapSet.t(String.t()),
          linked: MapSet.t(String.t()),
          roots: %{String.t() => {String.t(), String.t()}}
        }

  @doc "Reads the library's file paths."
  @spec load() :: t()
  def load, do: build(Library.ExternalIds.list_present_file_paths(), Library.Files.all_linked_paths())

  @doc "The reading for known paths: `watched` files, and every `linked` file (extras included)."
  @spec build([String.t()], [String.t()]) :: t()
  def build(watched, linked) when is_list(watched) and is_list(linked) do
    %__MODULE__{
      watched: MapSet.new(watched),
      linked: MapSet.new(watched ++ linked),
      roots: roots(watched)
    }
  end

  @doc """
  A watched library file of the target's release, the witness that the
  release landed.
  """
  @spec library_file(Target.t() | nil, t()) :: {:ok, String.t()} | :not_found
  def library_file(target, %__MODULE__{} = files) do
    case located(target, files) do
      {_root, file} -> {:ok, file}
      nil -> :not_found
    end
  end

  @doc "True when the library holds a watched file of the target's release."
  @spec in_library?(Target.t() | nil, t()) :: boolean()
  def in_library?(target, %__MODULE__{} = files), do: located(target, files) != nil

  @doc """
  True when every video file the release put on disk is a library file,
  extras included: nothing of it is still being imported, waiting in
  Review, waiting for episode mapping, or set aside.

  False when the release's root is not known (no library file of it yet)
  or holds no video file.
  """
  @spec all_in_library?(Target.t() | nil, t()) :: boolean()
  def all_in_library?(target, %__MODULE__{} = files) do
    with {root, _file} <- located(target, files),
         [_ | _] = on_disk <- Watcher.content_files(root) do
      Enum.all?(on_disk, &MapSet.member?(files.linked, &1))
    else
      _unknown_or_empty -> false
    end
  end

  # `{root, a watched file at or under it}`.
  defp located(%Target{} = target, files) do
    by_content_path(target.content_path, files) || by_release_name(target, files)
  end

  defp located(nil, _files), do: nil

  defp by_content_path(content_path, files) when is_binary(content_path) do
    cond do
      MapSet.member?(files.watched, content_path) ->
        {content_path, content_path}

      under = Enum.find(files.watched, &String.starts_with?(&1, content_path <> "/")) ->
        {content_path, under}

      true ->
        nil
    end
  end

  defp by_content_path(_content_path, _files), do: nil

  # Every name the target knows its release by: the Prowlarr title and the
  # name of the captured `content_path`, which is the on-disk release folder
  # or file name even when the path's prefix is another mount namespace.
  defp by_release_name(%Target{} = target, files) do
    [target.release_title, content_path_name(target.content_path)]
    |> Enum.reject(&is_nil/1)
    |> Enum.find_value(&Map.get(files.roots, Identity.normalize_title(&1)))
  end

  defp content_path_name(path) when is_binary(path), do: Path.rootname(Path.basename(path))
  defp content_path_name(_path), do: nil

  # Ancestor folders are indexed, not just the file name, so a pack's
  # release folder resolves though it never equals an episode's file name.
  # The file name is indexed with and without its extension: an indexer
  # that bakes the container into the release name as a trailing token
  # ("…x264-FS mkv") normalizes to the full file name. The first file seen
  # for a segment is kept; any file under a release folder is an equally
  # valid witness.
  defp roots(paths) do
    Enum.reduce(paths, %{}, fn path, roots ->
      path
      |> segments()
      |> Enum.reduce(roots, fn {name, root}, inner ->
        Map.put_new(inner, Identity.normalize_title(name), {root, path})
      end)
    end)
  end

  # `{segment name, path up to and including it}`; the file under both of
  # its names.
  defp segments(path) do
    case Path.split(path) do
      [] ->
        []

      parts ->
        {folders, [file]} = Enum.split(parts, -1)

        ancestors =
          folders
          |> Enum.scan(&Path.join(&2, &1))
          |> Enum.zip(folders)
          |> Enum.reject(fn {_root, name} -> name in ["/", ""] end)
          |> Enum.map(fn {root, name} -> {name, root} end)

        ancestors ++ Enum.uniq([{Path.rootname(file), path}, {file, path}])
    end
  end
end
