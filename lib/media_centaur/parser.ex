defmodule MediaCentaur.Parser do
  use Boundary, top_level?: true, check: [in: false, out: false]

  @moduledoc """
  Parses media file paths to extract title, year, type, season, and episode information.
  Pure module — no GenServer, no DB, no side effects.

  ## Patterns Recognised

  **Movie:**

      Movie.Name.YEAR.1080p.BluRay.x264-GROUP.mkv
      Movie Name (YEAR).mkv
      Movie Name YEAR.mkv
      /path/to/Movie Name (YEAR)/movie.mkv   # directory name used if file is generic

  **TV:**

      Show.Name.S01E05.Episode.Title.1080p.mkv
      Show Name - S01E05 - Episode Title.mkv
      Show.Name.S01E05-06.mkv                 # episode range: episode 5, last_episode 6 (`episode_range/1`)
      [Group] Show Name Season 2 - 05 [1A2B3C4D].mkv  # season wording, a dash, the episode
      /Show Name/Season 1/S01E05 - Title.mkv  # directory hints used
      /Show Season 1 PACK/Show - Episode 05 - Title.mkv  # season from ancestor directory
      [Group] Show Name - 05 [1A2B3C4D].mkv   # fansub name: absolute episode, no season

  ## Decision Tree

  `candidate_name/1` selects the best text source, then pattern matching
  (TV → season pack → movie → fansub episode → unknown) classifies the
  result, followed by title cleaning.

  **Season wording and a dash:** `Title Season N - EE` — the season in
  words, a dash, then an episode number of two or three digits (a version
  `v2` may follow it). It is one episode of the named season. Like the
  fansub reading it reads the file's own name, and a leading group tag is
  left out of the title.

  **Fansub release name:** `[Group] Title - NN [CRC]` — a leading group
  tag, the title, an absolute episode number (a version `v2` or a final
  marker `END` / `FINAL` may follow it) and nothing after it but bracketed
  or parenthesised blocks. It is tried last, after every other shape has
  declined the name, so it can only classify a name that would otherwise
  be `:unknown`. It reads the file's own name, never the directory-joined
  candidate: the join would put the show's name ahead of the group tag.
  The name states no season, so `season` is nil unless a season directory
  supplies one. `with_implied_season/2` fills it once the show is known —
  the parser never guesses a season from a name.

  **`candidate_name/1` fallback chain:**

  1. Parent is a season directory (`Season 1`, `S01`) → use grandparent (show name) + filename base
  2. Filename starts with the parent directory's release group
     (`group-show.s01e05` inside `Show.S01.1080p.x264-GROUP`) → use parent
     directory + the filename's episode marker, or the parent directory alone
     when the filename has no marker
  3. Filename is a bare episode marker (`S01E03`) → use parent directory + filename base
  4. Filename is generic or very short lowercase → use parent directory
  5. Otherwise → use filename base

  **Quality token stripping:** bracket patterns first, then quality keywords,
  then release groups. A trailing `Signed` (sign-language-interpreted
  broadcast) is stripped from TV and movie titles.

  **TV title extraction:** strips year tokens, cleans title, strips trailing
  season markers (`S01`), falls back to directory names when the result is empty.

  **Key constraint:** TV pattern `(.+?)SxxExx` requires at least one character
  before the S marker — bare episode filenames like `S01E03.mkv` won't match
  TV on their own, which is why `candidate_name/1` must prepend the show name
  from ancestor directories.
  """

  defmodule Result do
    @moduledoc false
    @enforce_keys [:file_path, :title, :type]
    defstruct [
      :file_path,
      :title,
      :year,
      :type,
      :season,
      :episode,
      :last_episode,
      :episode_title,
      :parent_title,
      :parent_year
    ]

    @type t :: %__MODULE__{
            file_path: String.t(),
            title: String.t(),
            year: integer() | nil,
            type: :movie | :tv | :extra | :unknown,
            season: integer() | nil,
            episode: integer() | nil,
            last_episode: integer() | nil,
            episode_title: String.t() | nil,
            parent_title: String.t() | nil,
            parent_year: integer() | nil
          }
  end

  @doc """
  The `{title, year}` a parsed file is looked up under. An extra is looked
  up under its parent title — the feature or show it belongs to — because
  that is the record it will be attached to.
  """
  @spec search_params(Result.t()) :: {String.t() | nil, integer() | nil}
  def search_params(%Result{type: :extra, parent_title: title, parent_year: year}), do: {title, year}
  def search_params(%Result{title: title, year: year}), do: {title, year}

  @doc """
  Resolves the effective media type for extras.

  Extras with a season number are TV extras; extras without are movie extras.
  Non-extra types pass through unchanged.
  """
  @spec effective_media_type(Result.t()) :: :movie | :tv | :extra | :unknown
  def effective_media_type(%Result{type: :extra, season: season}) when is_integer(season), do: :tv
  def effective_media_type(%Result{type: :extra}), do: :movie
  def effective_media_type(%Result{type: type}), do: type

  @doc """
  The season a name with no season marker belongs to, given the show's
  count of regular seasons: season 1 when the show has exactly one, no
  season otherwise (an unknown count included).

  This is the one-season rule. An absolute episode number or a
  whole-series pack on a show with several seasons could belong to any of
  them, so nothing is implied there. Every reader of an unmarked name —
  `Search.ReleaseCoverage`, `Search.TitleMatcher`, the import's
  `Pipeline.Stages.FetchMetadata` — asks here instead of restating it.
  """
  @spec implied_season(integer() | nil) :: 1 | nil
  def implied_season(1), do: 1
  def implied_season(_season_count), do: nil

  @doc """
  A parsed episode that names no season, given the season the show's
  season count implies (`implied_season/1`). A result with a season, with
  no episode, or of another type is returned as it is.
  """
  @spec with_implied_season(Result.t(), integer() | nil) :: Result.t()
  def with_implied_season(%Result{type: :tv, season: nil, episode: episode} = result, season_count)
      when is_integer(episode), do: %{result | season: implied_season(season_count)}

  def with_implied_season(%Result{} = result, _season_count), do: result

  @default_extras_dirs ~w(extras featurettes bonus sample samples)
  @default_extras_dirs_multi_word ["special features", "behind the scenes", "deleted scenes"]

  @generic_names ~w(movie video episode file index sample)

  @media_extensions ~w(.mkv .mp4 .avi .mov .wmv .m4v .flv .ts .m2ts .iso .webm .mpg .mpeg)

  # Quality tokens that signal the end of the meaningful title/episode portion
  @quality_pattern ~r/\b(2160p|1080p|720p|480p|4K|UHD|BluRay|BDRip|BDRemux|BDMux|WEB-DL|WEBRip|WEB|HDTV|DVDRip|Blu-ray|REMASTERED|REPACK|PROPER|COMPLETE|HYBRID|LIMITED|AMZN|ATVP|CRAV|HULU|iCMAL|iTA|ENG|ITA|FRE|DUAL)\b.*$/i

  @quality_bracket_pattern ~r/[\[(][^\])]*(1080|720|2160|BluRay|WEB|x26|HEVC|HDR|DDP|AAC|YTS|TGx)[^\])]*[\])]/i

  @release_group_pattern ~r/\s*-\s*([A-Za-z0-9][A-Za-z0-9.]*)$/

  @url_prefix_pattern ~r/^www\.\S+\s+-\s+/i

  # SxxExx pattern — captures show name, season, episode, optional episode title
  @tv_pattern ~r/^(.+?)[.\s_-]*[Ss](\d{1,2})[Ee](\d{1,2})(?:[.\s_-]+(.+?))?$/i

  # NxNN pattern — e.g. "Show Name 7x02 - Episode Title"
  @tv_nxnn_pattern ~r/^(.+?)[.\s_-]+(\d{1,2})x(\d{2,3})(?:[.\s_-]+(.+?))?$/i

  # An episode range (`episode_range/1`): the marker of the first episode,
  # then the numbers that follow it. A number that follows after a space or
  # with no dash needs its E, so "S01E05 - 24 Hours" is a title.
  @range_pattern ~r/(?<![0-9A-Za-z])(S(\d{1,2})[\s._-]?E(\d{1,3}))((?:[-–]\d{1,3}|[\s._]*[-–+&]?[\s._]*(?:S\2)?E\d{1,3})+)(?![0-9A-Za-z])/iu
  @range_nxnn_pattern ~r/(?<![0-9A-Za-z])((\d{1,2})x(\d{2,3}))((?:[-–](?:\2x)?\d{2,3})+)(?![0-9A-Za-z])/iu

  # Spelled-out "Season N Episode N" pattern — e.g. "Show (2022) Season 5 Episode 1- Title"
  @tv_spelled_pattern ~r/^(.+?)\s*Season\s+(\d+)\s*Episode\s+(\d+)[.\s_-]*(.+)?$/i

  # "Season N - EE" — season wording, a dash, an episode number of two or
  # three digits (optional version "v2"). One episode. A single digit after
  # the dash is left alone: "Season 1-3" is a range of seasons. A leading
  # group tag is not part of the title, and neither is a bracketed or
  # parenthesised block after the number.
  @tv_season_dash_pattern ~r/^(?:\[[^\]]+\][.\s_]*)?(.+?)[.\s_-]+Season[.\s_]+(\d{1,2})[.\s_]*-[.\s_]*(\d{2,3})(?:v\d+)?(?![0-9A-Za-z])(?:[.\s_-]+([^\[(|]+?))?(?:[.\s_]*[\[(|].*)?$/i

  # Spelled-out "Episode N" with no season in the filename — e.g.
  # "Show Name - Episode 01 - Title". Only classifies as TV when an ancestor
  # directory supplies the season (see parse_episode_word/2).
  @tv_episode_word_pattern ~r/^(.+?)[.\s_-]+Episode[.\s_]+(\d{1,3})(?:[.\s_-]+(.+?))?$/i

  # Fansub release name — "[Group] Show Name - 05 [1A2B3C4D]". A leading
  # group tag, the title, a hyphen, an absolute episode number (optional
  # version "v2", optional END / FINAL), then only bracketed or
  # parenthesised blocks to the end. The group tag and the block-only tail
  # are what keep an ordinary "Title - 05" from matching.
  @fansub_episode_pattern ~r/^\[[^\]]+\][\s._]*(.+?)[\s._]*-[\s._]*(\d{1,3})(?:v\d+)?(?:[\s._]+(?:END|FINAL))?(?:[\s._]*(?:\[[^\]]*\]|\([^)]*\)))*$/i

  # Season-only pack pattern (no episode number)
  @season_pack_pattern ~r/^(.+?)[.\s_-]*[Ss](\d{1,2})[.\s_-]/i

  # Year pattern for movies: 4 digits between 1900–2099 with surrounding separators (or end-of-string)
  @year_pattern ~r/[\s.\[(]((19|20)\d{2})(?:[\s.)\]]|$)/

  # Year pattern for TV: includes parentheses as valid delimiters
  @year_in_tv_title_pattern ~r/[\s._\[(]((19|20)\d{2})[\s._\])]/

  @spec parse(String.t(), keyword()) :: Result.t()
  def parse(file_path, opts \\ []) do
    file_path = scrub_utf8(file_path)
    base = Path.basename(file_path)

    # A range is read first and taken out of the name, so every pattern
    # below sees the first episode's marker alone.
    with {:range, {_season, first, last}, marker, whole} <- find_range(base),
         single = String.replace_suffix(file_path, base, String.replace(base, whole, marker)),
         %Result{type: :tv, episode: ^first} = result <- read(single, opts) do
      %{result | file_path: file_path, last_episode: last}
    else
      _no_range -> read(file_path, opts)
    end
  end

  @doc """
  The episode range a name states: `{season, first, last}`, `:malformed`
  for numbers written as a range that are not a run of episodes
  (`S01E05-E03`, `S01E05E07`), or `nil` when it states none.

  The one reader of these shapes, for a file's name and for a release's:

      S01E05-06   S01E05-E06   S01E05E06   S01E05 - E06   S01E05-S01E06
      S01E05+E06  S01E05 & E06  S01E05E06E07  1x05-06  1x05-1x06

  An en dash reads as a dash. One dash skips to the last episode
  (`S01E05-E08`); numbers joined any other way must each follow the one
  before.
  """
  @spec episode_range(String.t()) ::
          {non_neg_integer(), non_neg_integer(), pos_integer()} | :malformed | nil
  def episode_range(name) do
    case find_range(name) do
      {:range, range, _marker, _whole} -> range
      other -> other
    end
  end

  defp find_range(name) do
    case Regex.run(@range_pattern, name) || Regex.run(@range_nxnn_pattern, name) do
      [whole, marker, season, first, rest] ->
        first = String.to_integer(first)
        numbers = Regex.scan(~r/(\d+)(?=[^\dx]|$)/i, strip_repeated_season(rest))
        numbers = Enum.map(numbers, fn [_match, number] -> number end)
        judge_range(String.to_integer(season), first, numbers, rest, {marker, whole})

      nil ->
        nil
    end
  end

  # "-S01E06" repeats the season; only the episode numbers count.
  defp strip_repeated_season(rest), do: Regex.replace(~r/S\d{1,2}(?=E)|\d{1,2}x/i, rest, "")

  defp judge_range(season, first, raw_numbers, rest, {marker, whole}) do
    numbers = Enum.map(raw_numbers, &String.to_integer/1)
    last = List.last(numbers)
    single_dash? = length(numbers) == 1 and rest =~ ~r/[-–]/u

    cond do
      # "S01E05-720": three digits after a bare dash are a range only
      # beside a first episode of three.
      single_dash? and first < 100 and rest =~ ~r/^[-–]\d{3}$/u -> nil
      numbers == Enum.to_list((first + 1)..last//1) -> {:range, {season, first, last}, marker, whole}
      single_dash? and last > first -> {:range, {season, first, last}, marker, whole}
      true -> :malformed
    end
  end

  defp read(file_path, opts) do
    extras_dirs =
      Keyword.get(opts, :extras_dirs, @default_extras_dirs ++ @default_extras_dirs_multi_word)

    cond do
      extras_file?(file_path, extras_dirs) ->
        parse_extra(file_path, extras_dirs)

      sample_filename?(file_path) ->
        parse_sample(file_path)

      result = parse_compact_episode(file_path) ->
        result

      true ->
        candidate = candidate_name(file_path)
        candidate = strip_url_prefix(candidate)

        cond do
          match = Regex.run(@tv_pattern, candidate, capture: :all_but_first) ->
            parse_tv(file_path, match)

          match = Regex.run(@tv_nxnn_pattern, candidate, capture: :all_but_first) ->
            parse_tv(file_path, match)

          match = Regex.run(@tv_spelled_pattern, candidate, capture: :all_but_first) ->
            parse_tv(file_path, match)

          result = parse_season_dash(file_path) ->
            result

          result = parse_episode_word(file_path, candidate) ->
            result

          match = Regex.run(@season_pack_pattern, candidate, capture: :all_but_first) ->
            parse_season_pack(file_path, match)

          match = Regex.run(@year_pattern, candidate, capture: :all_but_first) ->
            parse_movie(file_path, candidate, match)

          result = parse_fansub_episode(file_path) ->
            result

          true ->
            parse_unknown(file_path, candidate)
        end
    end
  end

  # ---------------------------------------------------------------------------
  # Extras detection
  # ---------------------------------------------------------------------------

  defp extras_file?(file_path, extras_dirs) do
    find_extras_ancestor(file_path, extras_dirs) != nil
  end

  @sample_suffix_pattern ~r/-sample$/i

  defp sample_filename?(file_path) do
    base = base_without_media_extension(file_path)
    Regex.match?(@sample_suffix_pattern, base)
  end

  defp parse_sample(file_path) do
    parent = file_path |> Path.dirname() |> Path.basename()
    {parent_title, parent_year} = parse_parent_movie(parent)

    %Result{
      file_path: file_path,
      title: "Sample",
      type: :extra,
      parent_title: parent_title,
      parent_year: parent_year
    }
  end

  # Returns the index (in Path.split/1) of the extras directory ancestor, or nil
  defp find_extras_ancestor(file_path, extras_dirs) do
    parts = Path.split(file_path)
    downcased_dirs = Enum.map(extras_dirs, &String.downcase/1)

    parts
    |> Enum.with_index()
    |> Enum.drop(-1)
    |> Enum.find_value(fn {part, index} ->
      if String.downcase(part) in downcased_dirs, do: index
    end)
  end

  defp parse_extra(file_path, extras_dirs) do
    parts = Path.split(file_path)
    extras_index = find_extras_ancestor(file_path, extras_dirs)

    # Directories between the extras dir and the file (e.g. Featurettes/subdir/file.mkv → ["subdir"])
    intermediate_dirs = Enum.slice(parts, (extras_index + 1)..(length(parts) - 2)//1)
    base = base_without_media_extension(file_path)

    raw_title =
      case intermediate_dirs do
        [] -> base
        dirs -> Enum.join(dirs ++ [base], " - ")
      end

    cleaned = clean_title(raw_title, strip_release_group: false, strip_quality: false)

    # Never persist a nameless extra: if cleaning leaves nothing, keep the raw label.
    extra_title = if cleaned == "", do: base, else: cleaned

    {parent_title, parent_year, season} = parse_extra_parent(parts, extras_index)

    %Result{
      file_path: file_path,
      title: extra_title,
      year: nil,
      type: :extra,
      season: season,
      episode: nil,
      episode_title: nil,
      parent_title: parent_title,
      parent_year: parent_year
    }
  end

  defp parse_extra_parent(parts, extras_index) do
    above_extras = if extras_index > 0, do: Enum.at(parts, extras_index - 1)

    cond do
      # Layout A: directory above extras is a pure season dir (Season 1, S01)
      above_extras && season_directory?(above_extras) ->
        season = extract_season_number(above_extras)
        two_above = if extras_index > 1, do: Enum.at(parts, extras_index - 2)
        {title, year} = parse_parent_movie(two_above)
        {title, year, season}

      # Layout B: directory above extras contains embedded season marker
      above_extras && extract_embedded_season(above_extras) != nil ->
        season = extract_embedded_season(above_extras)
        {title, year} = parse_parent_with_season_stripped(above_extras)
        {title, year, season}

      # Movie extra
      true ->
        {title, year} = parse_parent_movie(above_extras)
        {title, year, nil}
    end
  end

  defp extract_season_number(dir) do
    case Regex.run(~r/^Season\s+(\d+)$/i, dir, capture: :all_but_first) do
      [num] ->
        String.to_integer(num)

      nil ->
        case Regex.run(~r/^[Ss](\d{1,2})$/, dir, capture: :all_but_first) do
          [num] -> String.to_integer(num)
          nil -> nil
        end
    end
  end

  defp extract_embedded_season(dir) do
    case Regex.run(~r/\bSeason\s+(\d+)/i, dir, capture: :all_but_first) do
      [num] ->
        String.to_integer(num)

      nil ->
        case Regex.run(~r/[.\s_-]S(\d{2})[.\s_-]/i, dir, capture: :all_but_first) do
          [num] -> String.to_integer(num)
          nil -> nil
        end
    end
  end

  defp parse_parent_with_season_stripped(dir_name) do
    # Strip from the season marker onward, then parse as a movie parent
    stripped = Regex.replace(~r/\s*\bSeason\s+\d+\b.*/i, dir_name, "")

    stripped =
      if stripped == dir_name do
        Regex.replace(~r/\s*[.\s_-]S\d{2}[.\s_-].*/i, dir_name, "")
      else
        stripped
      end

    parse_parent_movie(stripped)
  end

  defp parse_parent_movie(nil), do: {nil, nil}

  defp parse_parent_movie(dir_name) do
    # Pad with space so year pattern can match at boundaries
    padded = " " <> dir_name <> " "

    case Regex.run(@year_pattern, padded, capture: :all_but_first) do
      [year_str | _] ->
        year = String.to_integer(year_str)

        title =
          case Regex.run(~r/^(.+?)[\s.\[(]#{year_str}/, dir_name, capture: :all_but_first) do
            [raw_title] -> clean_title(raw_title, strip_release_group: false)
            nil -> clean_title(dir_name, strip_release_group: false)
          end

        {title, year}

      nil ->
        {clean_title(dir_name, strip_release_group: false), nil}
    end
  end

  # ---------------------------------------------------------------------------
  # Candidate name selection
  # ---------------------------------------------------------------------------

  defp candidate_name(file_path) do
    parts = Path.split(file_path)
    base = base_without_media_extension(file_path)
    parent = parts |> Enum.drop(-1) |> List.last()
    grandparent = parts |> Enum.drop(-2) |> List.last()

    cond do
      # File is inside a "Season N" or "S01" directory → use grandparent (show name) + file base
      # Skip the prepend when the base already carries its own show title before the
      # episode marker — otherwise a junk-laden pack folder (e.g. "Show (2006) Season 1-7
      # S01-S07 (...)") leaks its descriptor into the title. The prepend is only needed
      # for bare/partial episode filenames that lack a show name of their own.
      parent && season_directory?(parent) ->
        cond do
          base_has_own_tv_title?(base) -> base
          grandparent -> release_name_without_group(grandparent) <> " " <> base
          true -> base
        end

      # Scene release: the file carries the directory's release group as a
      # lowercase prefix ("group-show.s01e05") and often an abbreviated title,
      # so the directory names the release and the file supplies only its
      # episode marker, when it has one.
      parent && release_group_prefixed?(base, parent) ->
        case episode_marker(base) do
          nil -> parent
          marker -> release_name_without_group(parent) <> " " <> marker
        end

      # Bare episode filename (e.g. "S01E03") → prepend parent directory name
      bare_episode?(base) && parent ->
        release_name_without_group(parent) <> " " <> base

      # Generic or very short lowercase base → use parent directory
      generic_base?(base) && parent ->
        parent

      true ->
        base
    end
  end

  # A directory name prepended to a filename is a whole release name, so its
  # trailing release group goes here. The title segment later cut from the
  # joined candidate is not group-stripped — a hyphen before the episode
  # marker belongs to the title ("Sample-Show.S01E02"). Separators become
  # spaces first so a hyphenated title inside the name ("Sample-Show.Two")
  # cannot read as a group.
  defp release_name_without_group(dir) do
    dir
    |> String.replace(~r/[._]/, " ")
    |> then(&Regex.replace(@release_group_pattern, &1, ""))
  end

  defp season_directory?(dir) do
    Regex.match?(~r/^(Season\s+\d+|[Ss]\d{1,2})$/i, dir)
  end

  # True when the filename starts with the release group that ends the
  # directory name — "TEAM-show.s01e05" inside "Show.S01.1080p.x264-TEAM".
  defp release_group_prefixed?(base, dir) do
    case Regex.run(@release_group_pattern, dir, capture: :all_but_first) do
      [group] -> String.starts_with?(String.downcase(base), String.downcase(group) <> "-")
      nil -> false
    end
  end

  # The filename from its SxxExx marker onward, or nil when it has none.
  defp episode_marker(base) do
    case Regex.run(~r/(?:^|[.\s_-])([Ss]\d{1,2}[Ee]\d{1,2}.*)$/, base, capture: :all_but_first) do
      [marker] -> marker
      nil -> nil
    end
  end

  defp bare_episode?(base) do
    Regex.match?(~r/^[Ss]\d{1,2}[Ee]\d{1,2}$/, base)
  end

  # True when the filename already contains its own show title ahead of the
  # episode marker (SxxExx or NxNN) — i.e. cleaning the captured leading text
  # leaves a non-empty title. Such filenames are self-sufficient and must not
  # have an ancestor directory prepended (see candidate_name/1).
  defp base_has_own_tv_title?(base) do
    match =
      Regex.run(@tv_pattern, base, capture: :all_but_first) ||
        Regex.run(@tv_nxnn_pattern, base, capture: :all_but_first)

    case match do
      [raw_title | _] -> extract_tv_title(raw_title, base) != ""
      _ -> false
    end
  end

  # Only strip the extension if it's a known media format — prevents confusing
  # extensions from URL-style filenames like "www.site.org - Show S01E01"
  defp base_without_media_extension(path) do
    ext = path |> Path.extname() |> String.downcase()

    if ext in @media_extensions do
      Path.basename(path, Path.extname(path))
    else
      Path.basename(path)
    end
  end

  defp generic_base?(base) do
    lowercase_base = String.downcase(base)

    Enum.member?(@generic_names, lowercase_base) ||
      (base == lowercase_base && String.length(base) <= 10 &&
         not Regex.match?(~r/[Ss]\d{1,2}[Ee]\d{1,2}/, base))
  end

  # ---------------------------------------------------------------------------
  # URL prefix stripping
  # ---------------------------------------------------------------------------

  defp strip_url_prefix(candidate) do
    Regex.replace(@url_prefix_pattern, candidate, "")
  end

  # ---------------------------------------------------------------------------
  # Compact episode numbering (e.g. "501" = season 5, episode 01)
  # Only matches when the file is inside a season directory.
  # ---------------------------------------------------------------------------

  # Pattern: digits followed by optional separator and episode title (e.g. "501- My Title")
  @compact_episode_pattern ~r/^(\d{3,4})[.\s_-]*(.+)?$/

  defp parse_compact_episode(file_path) do
    parts = Path.split(file_path)
    parent = parts |> Enum.drop(-1) |> List.last()
    grandparent = parts |> Enum.drop(-2) |> List.last()
    base = base_without_media_extension(file_path)

    with true <- parent != nil and season_directory?(parent),
         season_from_dir when is_integer(season_from_dir) <- extract_season_number(parent),
         [digits, raw_episode_title] <-
           Regex.run(@compact_episode_pattern, base, capture: :all_but_first),
         {episode, _season_prefix} <- parse_compact_digits(digits, season_from_dir) do
      show_name = if grandparent, do: clean_title(grandparent), else: "Unknown"
      episode_title = extract_episode_title(raw_episode_title)

      %Result{
        file_path: file_path,
        title: show_name,
        year: nil,
        type: :tv,
        season: season_from_dir,
        episode: episode,
        episode_title: episode_title
      }
    else
      _ -> nil
    end
  end

  # Split compact digits into season prefix + episode. The season prefix must match
  # the season from the directory. E.g. "501" with season 5 → episode 01.
  defp parse_compact_digits(digits, season_from_dir) do
    season_str = Integer.to_string(season_from_dir)
    season_len = String.length(season_str)

    if String.starts_with?(digits, season_str) do
      episode_str = String.slice(digits, season_len..-1//1)

      case Integer.parse(episode_str) do
        {episode, ""} when episode > 0 -> {episode, season_str}
        _ -> nil
      end
    end
  end

  # ---------------------------------------------------------------------------
  # TV episode parsing
  # ---------------------------------------------------------------------------

  defp parse_tv(file_path, [raw_title, raw_season, raw_episode | rest]) do
    season = String.to_integer(raw_season)
    episode = String.to_integer(raw_episode)
    raw_episode_title = List.first(rest)

    year = extract_year_from_tv_title(raw_title) || extract_year_from_ancestors(file_path)
    title = extract_tv_title(raw_title, file_path)
    episode_title = extract_episode_title(raw_episode_title)

    %Result{
      file_path: file_path,
      title: title,
      year: year,
      type: :tv,
      season: season,
      episode: episode,
      episode_title: episode_title
    }
  end

  defp extract_tv_title(raw_title, file_path) do
    # Strip year tokens before cleaning so they don't appear in the title
    cleaned =
      raw_title
      |> strip_year_tokens()
      |> clean_title(strip_release_group: false)
      |> strip_trailing_season_marker()
      |> strip_sign_language_tag()

    if cleaned == "" do
      # Title was blank — use show directory name
      file_path
      |> Path.split()
      |> Enum.drop(-1)
      |> List.last()
      |> then(fn dir ->
        if dir && season_directory?(dir) do
          file_path |> Path.split() |> Enum.drop(-2) |> List.last()
        else
          dir
        end
      end)
      |> then(&if(&1, do: strip_trailing_season_marker(clean_title(&1)), else: ""))
    else
      cleaned
    end
  end

  # Strip year tokens (with optional surrounding parens/brackets/separators) anywhere in string
  defp strip_year_tokens(text) do
    String.trim(Regex.replace(~r/\s*[\[(]?(19|20)\d{2}[\])]?\s*/, text, " "))
  end

  defp strip_trailing_season_marker(title) do
    Regex.replace(~r/\s+[Ss]\d{1,2}$/, title, "")
  end

  # UK broadcaster releases mark a sign-language-interpreted broadcast by
  # appending "Signed" to the title (`Show.Signed.S01E01`). It is a
  # release tag, not part of the title; only the trailing word is stripped,
  # so a title that starts with "Signed" keeps it.
  defp strip_sign_language_tag(title) do
    Regex.replace(~r/(?<=\S)\s+Signed$/i, title, "")
  end

  defp extract_year_from_tv_title(raw_title) do
    # Pad with space so the leading delimiter character class can match at position 0
    padded = " " <> raw_title <> " "

    case Regex.run(@year_in_tv_title_pattern, padded, capture: :all_but_first) do
      [year_str | _] -> String.to_integer(year_str)
      nil -> nil
    end
  end

  defp extract_year_from_ancestors(file_path) do
    parts = Path.split(file_path)
    parent = parts |> Enum.drop(-1) |> List.last()
    grandparent = parts |> Enum.drop(-2) |> List.last()

    extract_premiere_year(parent) || extract_premiere_year(grandparent)
  end

  defp extract_premiere_year(nil), do: nil

  defp extract_premiere_year(dir) do
    # Strip remaster/remux year markers so they aren't mistaken for premiere years
    cleaned = Regex.replace(~r/\(?\s*(19|20)\d{2}\s+remaster(ed)?\s*\)?/i, dir, "")
    extract_year_from_tv_title(cleaned)
  end

  defp extract_episode_title(nil), do: nil
  defp extract_episode_title(""), do: nil

  defp extract_episode_title(raw) do
    cleaned =
      raw
      |> then(&Regex.replace(@quality_bracket_pattern, &1, ""))
      |> then(&Regex.replace(@quality_pattern, &1, ""))
      |> then(&Regex.replace(@release_group_pattern, &1, ""))
      |> String.replace(~r/[._]/, " ")
      |> String.replace(~r/\s+/, " ")
      |> String.trim()
      |> title_case()

    if cleaned != "", do: cleaned
  end

  # ---------------------------------------------------------------------------
  # "Episode NN" word marker (no SxxExx in the filename)
  # Only matches when an ancestor directory supplies the season — a bare
  # "Show - Episode 3" with no season context stays on the fallback path.
  # ---------------------------------------------------------------------------

  # Reads the file's own name, as the fansub reading does: the
  # directory-joined candidate would put the show's name ahead of the
  # group tag.
  defp parse_season_dash(file_path) do
    base = base_without_media_extension(file_path)

    case Regex.run(@tv_season_dash_pattern, base, capture: :all_but_first) do
      nil -> nil
      match -> parse_tv(file_path, match)
    end
  end

  defp parse_episode_word(file_path, candidate) do
    with [raw_title, raw_episode | rest] <-
           Regex.run(@tv_episode_word_pattern, candidate, capture: :all_but_first),
         season when is_integer(season) <- season_from_ancestors(file_path) do
      raw_episode_title = List.first(rest)

      %Result{
        file_path: file_path,
        title: extract_tv_title(raw_title, file_path),
        year: extract_year_from_tv_title(raw_title) || extract_year_from_ancestors(file_path),
        type: :tv,
        season: season,
        episode: String.to_integer(raw_episode),
        episode_title: extract_episode_title(raw_episode_title)
      }
    else
      _ -> nil
    end
  end

  defp season_from_ancestors(file_path) do
    parts = Path.split(file_path)
    parent = parts |> Enum.drop(-1) |> List.last()
    grandparent = parts |> Enum.drop(-2) |> List.last()

    Enum.find_value([parent, grandparent], fn dir ->
      dir && (extract_season_number(dir) || extract_embedded_season(dir))
    end)
  end

  # ---------------------------------------------------------------------------
  # Fansub release name ("[Group] Show - 05 [CRC]")
  # Read from the file's own name. The season is a season directory's when
  # there is one; the name itself never states it.
  # ---------------------------------------------------------------------------

  defp parse_fansub_episode(file_path) do
    base = base_without_media_extension(file_path)

    with [raw_title, raw_episode] <-
           Regex.run(@fansub_episode_pattern, base, capture: :all_but_first),
         title when title != "" <- extract_tv_title(raw_title, file_path) do
      %Result{
        file_path: file_path,
        title: title,
        year: extract_year_from_tv_title(raw_title),
        type: :tv,
        season: season_from_ancestors(file_path),
        episode: String.to_integer(raw_episode),
        episode_title: nil
      }
    else
      _ -> nil
    end
  end

  # ---------------------------------------------------------------------------
  # Season pack parsing
  # ---------------------------------------------------------------------------

  defp parse_season_pack(file_path, [raw_title, raw_season | _]) do
    season = String.to_integer(raw_season)
    title = clean_title(raw_title, strip_release_group: false)

    %Result{
      file_path: file_path,
      title: title,
      year: nil,
      type: :tv,
      season: season,
      episode: nil,
      episode_title: nil
    }
  end

  # ---------------------------------------------------------------------------
  # Movie parsing
  # ---------------------------------------------------------------------------

  defp parse_movie(file_path, candidate, [year_str | _]) do
    year = String.to_integer(year_str)

    title =
      case Regex.run(~r/^(.+?)[\s.\[(]#{year_str}/, candidate, capture: :all_but_first) do
        [raw_title] -> raw_title |> clean_title(strip_release_group: false) |> strip_sign_language_tag()
        nil -> clean_title(candidate)
      end

    %Result{
      file_path: file_path,
      title: title,
      year: year,
      type: :movie,
      season: nil,
      episode: nil,
      episode_title: nil
    }
  end

  # ---------------------------------------------------------------------------
  # Unknown fallback
  # ---------------------------------------------------------------------------

  defp parse_unknown(file_path, candidate) do
    %Result{
      file_path: file_path,
      title: clean_title(candidate),
      year: nil,
      type: :unknown,
      season: nil,
      episode: nil,
      episode_title: nil
    }
  end

  # ---------------------------------------------------------------------------
  # Title cleaning
  # ---------------------------------------------------------------------------

  # The `u` flag is load-bearing: without it, PCRE compiles the ꞉
  # (U+A789, three bytes) into the class as raw bytes, so the class
  # matches those bytes *individually* — corrupting any valid multibyte
  # title whose encoding happens to contain one of them (observed with
  # „ U+201E, whose 0x9E byte was replaced, leaving invalid UTF-8).
  defp clean_title(raw, opts \\ []) do
    raw
    |> String.replace(~r/[._꞉]/u, " ")
    |> String.replace(~r/\s+/, " ")
    |> then(fn cleaned ->
      # Quality stripping assumes a scene-release filename, where a source/quality
      # token (1080p, BluRay, WEB) marks the end of the title and everything after
      # it is junk. Curated extra labels are not scene releases — a folder literally
      # named "Web Previews" would have its whole title eaten by the WEB(-DL) token —
      # so callers parsing extras pass `strip_quality: false`.
      if Keyword.get(opts, :strip_quality, true) do
        cleaned
        |> then(&Regex.replace(@quality_bracket_pattern, &1, ""))
        |> then(&Regex.replace(@quality_pattern, &1, ""))
      else
        cleaned
      end
    end)
    |> then(fn cleaned ->
      if Keyword.get(opts, :strip_release_group, true),
        do: Regex.replace(@release_group_pattern, cleaned, ""),
        else: cleaned
    end)
    |> then(&Regex.replace(~r/\s*\(\d{4}\)\s*$/, &1, ""))
    |> String.trim()
    |> then(&Regex.replace(~r/[-_\s]+$/, &1, ""))
    |> String.trim()
    |> title_case()
  end

  # Linux file paths are raw bytes with no encoding guarantee, and the
  # unicode-mode regexes in this module raise on invalid UTF-8 — scrub
  # once at the entry so every downstream step sees a valid string.
  defp scrub_utf8(string) do
    if String.valid?(string), do: string, else: String.replace_invalid(string)
  end

  defp title_case(""), do: ""

  defp title_case(text) do
    text
    |> String.split(" ")
    |> Enum.map_join(" ", &capitalize_word/1)
  end

  defp capitalize_word(""), do: ""

  defp capitalize_word(word) do
    {first, rest} = String.split_at(word, 1)
    String.upcase(first) <> rest
  end
end
