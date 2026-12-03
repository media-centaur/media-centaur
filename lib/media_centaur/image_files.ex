defmodule MediaCentaur.ImageFiles do
  use Boundary, top_level?: true, check: [in: false, out: false]

  @moduledoc """
  Shared image download and storage service.

  Any context can call this to download an image from a URL, optionally
  resize it, and write it to disk. Does not own queuing, retry scheduling,
  or database records — those stay in their respective contexts. Requests
  go through `MediaCentaur.HttpClient` without Req's own retries, since
  the image pipeline schedules retries itself.

  Images come from more than one upstream (the TMDB image CDN, the Steam
  CDN), so every download names its `:upstream` — the caller knows, this
  module does not.
  """

  alias MediaCentaur.HttpClient
  alias MediaCentaur.Settings.Config

  @web_prefix "/media-images/"

  @doc """
  Web URL for an image file's relative path, as served by
  `MediaCentaurWeb.Plugs.ImageServer` at `/media-images/*` — library
  artwork, TMDB artwork holds and app art alike.

  The single owner of that route prefix — build image `src` URLs through
  here rather than hand-interpolating `"/media-images/\#{path}"`, which
  drifts across call sites and couples every builder to the string.
  `nil` in → `nil` out, so callers can forward an optional path without
  a guard.
  """
  @spec web_path(String.t() | nil) :: String.t() | nil
  def web_path(nil), do: nil
  def web_path(relative_path) when is_binary(relative_path), do: @web_prefix <> relative_path

  @doc "`web_path/1` with the immutable-cache version `ImageServer` honours: a replaced master mints a new URL."
  @spec web_path(String.t(), non_neg_integer()) :: String.t()
  def web_path(relative_path, version)
      when is_binary(relative_path) and is_integer(version) and version >= 0,
      do: web_path(relative_path) <> "?v=#{version}"

  @doc """
  The on-disk path of an app-owned image under the data dir: what
  `ImageServer` opens for `web_path/1` of the same relative path when no
  media directory holds it. The one derivation the data-dir stores
  share (`TmdbArtwork`, `Apps.Artwork`, `Social.AvatarStore`). Raises
  when no data dir is configured: an artwork path is never relative to
  the working directory.
  """
  @spec on_disk_path(String.t()) :: String.t()
  def on_disk_path(relative_path) when is_binary(relative_path) do
    data_dir = Config.get(:data_dir) || raise(ArgumentError, "data_dir is not configured")
    Path.join(data_dir, relative_path)
  end

  @doc """
  Writes bytes at a data-dir-relative path, creating its directory. The
  one write `Social.AvatarStore` and `Profiles.PictureStore` make.
  `Apps.Artwork` keeps its own non-raising write because its caller
  handles `{:error, _}`.
  """
  @spec write_file(String.t(), binary()) :: :ok
  def write_file(relative_path, bytes) when is_binary(relative_path) and is_binary(bytes) do
    dest = on_disk_path(relative_path)
    File.mkdir_p!(Path.dirname(dest))
    File.write!(dest, bytes)
  end

  @doc "Removes the file at a data-dir-relative path. A file already gone is what we wanted."
  @spec remove_file(String.t()) :: :ok
  def remove_file(relative_path) when is_binary(relative_path) do
    path = on_disk_path(relative_path)

    case File.rm(path) do
      :ok -> :ok
      {:error, :enoent} -> :ok
      {:error, reason} -> raise File.Error, reason: reason, action: "remove file", path: path
    end
  end

  @doc "The versioned URL for a data-dir-relative path, or nil when no file is there."
  @spec url_if_present(String.t(), non_neg_integer()) :: String.t() | nil
  def url_if_present(relative_path, version) when is_binary(relative_path) do
    if File.regular?(on_disk_path(relative_path)), do: web_path(relative_path, version)
  end

  @doc """
  The relative path a `/media-images/` URL names, any query dropped — the
  inverse of `web_path/1`. `nil` for any other URL, so a caller checking a
  file on disk skips URLs this route does not serve.
  """
  @spec relative_path(String.t() | nil) :: String.t() | nil
  def relative_path(@web_prefix <> rest), do: rest |> String.split("?", parts: 2) |> hd()
  def relative_path(_url), do: nil

  @doc """
  Downloads an image from `url`, optionally resizes it, and writes to `dest_path`.

  Options:
  - `:upstream` — required; the `MediaCentaur.HttpClient.Upstream` id the URL belongs to.
  - `:resize` — `{:fit, width, height}` or `{:longest_edge, max}`. Skipped if image is already smaller.
  - `:format` — `:jpg` (default) or `:png`. Determines write options.

  Returns `{:ok, dest_path}` on success, `{:error, category, reason}` on failure.
  Category is `:permanent` (will never succeed) or `:transient` (might work later).
  """
  def download(url, dest_path, opts \\ []) do
    dest_path |> Path.dirname() |> File.mkdir_p!()

    resize = Keyword.get(opts, :resize)
    format = Keyword.get(opts, :format, :jpg)

    with {:ok, body} <- fetch(url, Keyword.fetch!(opts, :upstream)),
         {:ok, image} <- open(body),
         {:ok, resized} <- maybe_resize(image, resize),
         :ok <- write(resized, dest_path, format) do
      {:ok, dest_path}
    else
      {:error, reason} -> {:error, categorize(reason), reason}
    end
  end

  # Smallest legitimate image we expect to see on the wire. Logo PNGs
  # land in the 3-30 KB range; even a 16x16 favicon is well over 1 KB.
  # Anything under this is overwhelmingly an error envelope (TMDB JSON
  # error ~200B), an HTML 4xx page, or a placeholder GIF (43B). We
  # treat them as permanent failures so they never land on disk.
  @raw_min_bytes 1024

  @doc """
  Downloads raw bytes from `url` and writes directly to `dest_path`.
  No image processing — just HTTP fetch + disk write.

  Rejects responses smaller than #{@raw_min_bytes} bytes (no real
  image we serve is that small) with
  `{:error, :permanent, {:body_too_small, url, byte_size}}` so partial
  / error-envelope downloads can't masquerade as valid images.

  Options: `:upstream` — required, as for `download/3`.

  Returns `{:ok, dest_path}` or `{:error, category, reason}`.
  """
  def download_raw(url, dest_path, opts) do
    dest_path |> Path.dirname() |> File.mkdir_p!()

    case fetch(url, Keyword.fetch!(opts, :upstream)) do
      {:ok, body} when is_binary(body) and byte_size(body) >= @raw_min_bytes ->
        File.write!(dest_path, body)
        {:ok, dest_path}

      {:ok, body} when is_binary(body) ->
        {:error, :permanent, {:body_too_small, url, byte_size(body)}}

      {:error, reason} ->
        {:error, categorize(reason), reason}
    end
  end

  # The master's quality, then the steps down when it does not fit.
  @webp_qualities [82, 70, 55, 40, 25]

  @typedoc "A rectangle of the picture in its own oriented pixels: the left, the top, the width, the height."
  @type crop :: {non_neg_integer(), non_neg_integer(), pos_integer(), pos_integer()}

  @typedoc "A master's size in pixels: the width and the height."
  @type size :: {pos_integer(), pos_integer()}

  @doc """
  A WebP master of `size` from the image file at `path`, returned in
  memory at most `cap` long: the avatar a sender publishes. The cut is
  `cut/3`'s. Quality starts at 82 and steps down until the bytes fit;
  `{:error, :too_large}` when the lowest step does not. `{:error, reason}`
  when the file is not an image libvips can open.
  """
  @spec webp_master(String.t(), size(), pos_integer(), crop: crop() | nil) ::
          {:ok, binary()} | {:error, :too_large | term()}
  def webp_master(path, {width, height} = size, cap, crop: crop)
      when is_binary(path) and is_integer(width) and width > 0 and is_integer(height) and height > 0 and
             is_integer(cap) and cap > 0 do
    with {:ok, master} <- cut(path, size, crop) do
      webp_under(master, cap, @webp_qualities)
    end
  end

  @doc """
  A JPEG master of `size` from the image file at `path`, returned in
  memory: an app's banner. The cut is `cut/3`'s. `{:error, reason}` when
  the file is not an image libvips can open.
  """
  @spec jpeg_master(String.t(), size(), crop: crop() | nil) :: {:ok, binary()} | {:error, term()}
  def jpeg_master(path, {width, height} = size, crop: crop)
      when is_binary(path) and is_integer(width) and width > 0 and is_integer(height) and height > 0 do
    with {:ok, master} <- cut(path, size, crop) do
      Image.write(master, :memory, suffix: ".jpg", quality: 88, strip_metadata: true)
    end
  end

  # The picture is first turned the way up its orientation tag says (a
  # phone photo's pixels are often stored sideways; a browser shows them
  # turned, and a crop chosen on that preview is in the turned frame),
  # then `crop` — a rectangle in those pixels — is cut, or the largest
  # centred rectangle of the master's shape when it is nil, off the
  # picture or degenerate. The cut fills `size`, its centre kept when a
  # rounded crop is a pixel off the shape, and is flattened onto black.
  # Each encoder strips the source's metadata: a photo's EXIF carries its
  # GPS position, device and time. A truncated file with a sound header
  # opens without error and yields a partly grey master, so the person
  # sees the result before it is kept. `path` is a file the app wrote (an
  # upload's temp file), never a user-typed name: libvips reads loader
  # options after a `[` in it.
  defp cut(path, {width, height} = size, crop) do
    with {:ok, image} <- Image.open(path),
         {:ok, {upright, _turn}} <- Image.autorotate(image),
         {x, y, cut_width, cut_height} = crop_rect(upright, size, crop),
         {:ok, cut} <- Image.crop(upright, x, y, cut_width, cut_height),
         {:ok, resized} <- Image.thumbnail(cut, width, height: height, fit: :cover) do
      Image.flatten(resized)
    end
  end

  # The rectangle to cut: the given one when it lies on the picture, else
  # the largest centred one of the master's shape.
  defp crop_rect(image, size, {x, y, width, height})
       when is_integer(x) and is_integer(y) and is_integer(width) and is_integer(height) do
    on_picture? =
      x >= 0 and y >= 0 and width > 0 and height > 0 and
        x + width <= Image.width(image) and y + height <= Image.height(image)

    if on_picture?, do: {x, y, width, height}, else: crop_rect(image, size, nil)
  end

  defp crop_rect(image, {master_width, master_height}, _none_or_bad) do
    picture_width = Image.width(image)
    picture_height = Image.height(image)

    {width, height} =
      if picture_width * master_height > picture_height * master_width do
        {div(picture_height * master_width, master_height), picture_height}
      else
        {picture_width, div(picture_width * master_height, master_width)}
      end

    {div(picture_width - width, 2), div(picture_height - height, 2), width, height}
  end

  defp webp_under(_image, _cap, []), do: {:error, :too_large}

  defp webp_under(image, cap, [quality | lower]) do
    case Image.write(image, :memory, suffix: ".webp", quality: quality, strip_metadata: true) do
      {:ok, bytes} when byte_size(bytes) <= cap -> {:ok, bytes}
      {:ok, _too_big} -> webp_under(image, cap, lower)
      {:error, _reason} = error -> error
    end
  end

  # Fixed ladder of derivative widths. A requested width snaps UP to the
  # nearest tier, bounding the number of cached variants per image (max one
  # file per tier) while still giving `srcset`/DPR enough granularity. Tiers
  # cover thumbnail tiles (160) through near-full backdrops (1920); anything
  # wider is served from the master untouched.
  @derivative_widths [160, 240, 320, 480, 640, 960, 1280, 1920]

  @doc """
  Returns a path to a width-constrained JPEG/PNG derivative of a local master
  image, generating and caching it on first request.

  `requested_width` constrains the **width** in every orientation — a 2:3
  poster at 240 is 240x360, not the 160x240 that fitting it into a
  240x240 box would give. It snaps UP to the fixed width ladder. The derivative is
  cached to disk and reused until the master is rewritten (a TMDB re-scrape
  bumps the master's mtime, which invalidates the cache). The output format
  matches the master's (so transparent logos keep their alpha).

  Two cases return the master path **unchanged** rather than a derivative —
  both protect quality by never upscaling:

  - the snapped width is at or above the master's own width, or
  - the requested width exceeds the ladder ceiling (caller wants full res).

  Returns `{:ok, path}` (a derivative or the master) or `{:error, reason}`;
  callers should fall back to the master on error so the image always renders.
  """
  def derivative(master_path, requested_width)
      when is_binary(master_path) and is_integer(requested_width) and requested_width > 0 do
    case snap_width(requested_width) do
      :full ->
        {:ok, master_path}

      width ->
        cache_path = derivative_cache_path(master_path, width)

        if derivative_fresh?(cache_path, master_path) do
          {:ok, cache_path}
        else
          build_derivative(master_path, width, cache_path)
        end
    end
  end

  @doc """
  Deletes every cached width derivative of `master_path` and returns the count
  removed. Used when a master is re-fetched at a new resolution — the stale
  derivatives are reclaimed immediately rather than waiting for the lazy
  mtime-based regeneration to overwrite them. Safe to call when none exist.
  """
  @spec purge_derivatives_for(String.t()) :: non_neg_integer()
  def purge_derivatives_for(master_path) when is_binary(master_path) do
    derivative_root()
    |> Path.join("#{derivative_key(master_path)}-*")
    |> Path.wildcard()
    |> Enum.count(&(File.rm(&1) == :ok))
  end

  defp snap_width(requested) do
    Enum.find(@derivative_widths, :full, &(&1 >= requested))
  end

  defp derivative_cache_path(master_path, width) do
    ext =
      master_path
      |> Path.extname()
      |> String.downcase()
      |> case do
        ".png" -> ".png"
        _ -> ".jpg"
      end

    # `<key>-<n>w`, not the `<key>-w<n>` this used before the width fix: the
    # old name marks a file constrained by its longest side, so the rename is
    # what stops a stale portrait derivative from being served forever. Those
    # files share the key prefix, so `purge_derivatives_for/1` sweeps both
    # generations whenever a master is re-fetched.
    Path.join(derivative_root(), "#{derivative_key(master_path)}-#{width}w#{ext}")
  end

  defp derivative_key(master_path) do
    Base.url_encode64(:crypto.hash(:sha256, master_path), padding: false)
  end

  # Derivatives live under the app data dir so they survive restarts and never
  # touch the (possibly read-only / network-mounted) media image caches. The
  # per-process override lets async tests redirect the cache into a tmp dir
  # without mutating global config.
  defp derivative_root do
    base =
      Process.get(:image_derivative_root) ||
        Config.get(:data_dir) ||
        System.tmp_dir!()

    Path.join(base, "image-derivatives")
  end

  defp derivative_fresh?(cache_path, master_path) do
    with {:ok, %{mtime: cache_mtime}} <- File.stat(cache_path),
         {:ok, %{mtime: master_mtime}} <- File.stat(master_path) do
      cache_mtime >= master_mtime
    else
      _ -> false
    end
  end

  defp build_derivative(master_path, width, cache_path) do
    with {:ok, image} <- open_file(master_path),
         {master_width, master_height, _bands} <- Image.shape(image) do
      if master_width <= width do
        {:ok, master_path}
      else
        cache_path |> Path.dirname() |> File.mkdir_p!()

        # `Image.thumbnail/3`'s integer argument is the LONGEST SIDE, not the
        # width. Handing it `width` fits the master into a width x width box,
        # which is the same thing for a landscape backdrop and two thirds of
        # the asked-for width for a 2:3 poster. Passing the aspect-correct
        # "<width>x<height>" makes the constraint the width in every
        # orientation, which is what `?w=` claims and what callers size for.
        height = round(width * master_height / master_width)

        with {:ok, thumb} <- Image.thumbnail(image, "#{width}x#{height}", resize: :down),
             {:ok, _} <- Image.write(thumb, cache_path, derivative_write_opts(cache_path)) do
          {:ok, cache_path}
        end
      end
    end
  end

  defp open_file(path) do
    case Image.open(path) do
      {:ok, image} -> {:ok, image}
      {:error, reason} -> {:error, {:image_open_failed, reason}}
    end
  end

  defp derivative_write_opts(cache_path) do
    case Path.extname(cache_path) do
      ".png" -> [suffix: ".png"]
      _ -> [suffix: ".jpg", quality: 82]
    end
  end

  # --- HTTP ---

  defp fetch(url, upstream) do
    client = HttpClient.new(__MODULE__, upstream: upstream, retry: false, decode_body: false)

    case Req.get(client, url: url) do
      {:ok, %{status: 200, body: body}} ->
        {:ok, body}

      {:ok, %{status: status}} ->
        {:error, {:http_error, status, url}}

      {:error, reason} ->
        {:error, {:download_failed, url, reason}}
    end
  rescue
    _ -> {:error, {:download_failed, url, :unavailable}}
  end

  # --- Image operations ---

  defp open(binary) do
    case Image.from_binary(binary) do
      {:ok, image} -> {:ok, image}
      {:error, reason} -> {:error, {:image_open_failed, reason}}
    end
  end

  defp maybe_resize(image, nil), do: {:ok, image}

  defp maybe_resize(image, target) do
    {width, height, _bands} = Image.shape(image)

    if should_resize?(width, height, target) do
      do_resize(image, target)
    else
      {:ok, image}
    end
  end

  defp should_resize?(width, height, {:fit, target_w, target_h}) do
    width > target_w or height > target_h
  end

  defp should_resize?(width, height, {:longest_edge, max_edge}) do
    max(width, height) > max_edge
  end

  defp do_resize(image, {:fit, target_w, target_h}) do
    case Image.thumbnail(image, target_w, height: target_h, resize: :down) do
      {:ok, resized} -> {:ok, resized}
      {:error, reason} -> {:error, {:resize_failed, reason}}
    end
  end

  defp do_resize(image, {:longest_edge, max_edge}) do
    case Image.thumbnail(image, max_edge, resize: :down) do
      {:ok, resized} -> {:ok, resized}
      {:error, reason} -> {:error, {:resize_failed, reason}}
    end
  end

  # --- Write ---

  defp write(image, dest_path, format) do
    case Image.write(image, dest_path, write_opts(format)) do
      {:ok, _} -> :ok
      {:error, reason} -> {:error, {:write_failed, dest_path, reason}}
    end
  end

  defp write_opts(:png), do: [suffix: ".png"]
  defp write_opts(:jpg), do: [suffix: ".jpg", quality: 90]

  @doc """
  The `MediaCentaur.Log` metadata for a line reporting a failed download's
  `reason`: `[mc_incident: :skip]` when the upstream failed the request (a
  transport error or an error status), `[]` otherwise.

  An upstream's failures are counted by `MediaCentaur.HttpClient.Traffic`,
  and the `:http` subsystem raises a fault when most requests to the image
  CDN fail (`MediaCentaur.HttpClient.IncidentContext`). One failed request
  is a console line; minting it as a `:log` incident as well files one
  condition twice. A failure on this side — an image that will not open,
  a resize, a write — is no upstream's evidence and reaches incidents.
  """
  @spec incident_metadata(term()) :: keyword()
  def incident_metadata({:download_failed, _url, _reason}), do: [mc_incident: :skip]
  def incident_metadata({:http_error, _status, _url}), do: [mc_incident: :skip]
  def incident_metadata(_reason), do: []

  # --- Error categorization ---

  @permanent_statuses [400, 401, 403, 404, 405, 410, 451]

  defp categorize({:http_error, status, _url}) when status in @permanent_statuses, do: :permanent
  defp categorize({:http_error, _status, _url}), do: :transient
  defp categorize({:download_failed, _url, _reason}), do: :transient
  defp categorize({:image_open_failed, _reason}), do: :permanent
  defp categorize({:resize_failed, _reason}), do: :permanent
  defp categorize({:write_failed, _path, _reason}), do: :transient
end
