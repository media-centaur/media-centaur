defmodule MediaCentaur.Search.ReleaseRedFlags do
  @moduledoc """
  Conservative detector for fake-release malware bait in release
  titles — the `Sample.Movie.2026.1080p.exe` pattern: an indexer
  result whose name advertises an executable or password-protected
  archive instead of a video.

  Flagged releases are **never auto-picked** (planner options, worker
  best-match, alternatives lists all filter through here). The check
  is deliberately token-based — `exe` as a delimited token trips it,
  `Executive` does not — and the list stays short: false positives
  hide legitimate releases (campaign risk #3's twin), so only
  unambiguous bait shapes belong here. Append-only test table per
  ADR-027.

  Pure module — no I/O.
  """

  # File types a desktop runs when opened: programs, installers, scripts
  # and shortcuts. No video release ships one.
  @executable_types ~w(exe scr bat cmd msi com lnk apk vbs js ps1 pif hta)

  # Types that also occur in honest release names (a site's `.com`, a
  # group's initials), so only a file's extension is read as one.
  @ambiguous_in_a_name ~w(com js)
  @executable_tokens @executable_types -- @ambiguous_in_a_name

  @token_delimiters ~r/[\s._\-\[\]\(\)]+/

  # Password-protected archive bait.
  @password_bait ~r/\bpassword\b/i

  # No legitimate video release is this small — the classic bait payload
  # is a 1–5MB executable. Conservative floor: real episodes start around
  # 50MB even at SD; 25MB keeps a wide margin against false positives.
  @min_plausible_video_bytes 25 * 1024 * 1024

  @spec suspicious?(String.t()) :: boolean()
  def suspicious?(title) when is_binary(title) do
    executable_token?(title) or Regex.match?(@password_bait, title)
  end

  @doc """
  Whether a file's extension is an executable type. The one list of such
  types: a release name is checked against the part of it that is
  unambiguous as a name token, a delivered file against all of it.
  """
  @spec executable_file?(String.t()) :: boolean()
  def executable_file?(name) when is_binary(name) do
    name
    |> Path.extname()
    |> String.downcase()
    |> String.trim_leading(".")
    |> Kernel.in(@executable_types)
  end

  defp executable_token?(title) do
    title
    |> String.downcase()
    |> String.split(@token_delimiters, trim: true)
    |> Enum.any?(&(&1 in @executable_tokens))
  end

  @doc """
  Full-result check: the title patterns plus a size floor — a release
  claiming video content at under #{div(@min_plausible_video_bytes, 1024 * 1024)}MB
  is bait regardless of what it's named. Unknown size falls back to the
  title check alone.
  """
  @spec suspicious?(String.t(), integer() | nil) :: boolean()
  def suspicious?(title, nil), do: suspicious?(title)

  def suspicious?(title, size_bytes) when is_integer(size_bytes) do
    suspicious?(title) or size_bytes < @min_plausible_video_bytes
  end
end
