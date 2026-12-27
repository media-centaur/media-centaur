defmodule MediaCentaur.Format do
  @moduledoc """
  Shared formatting helpers for log messages and display.
  """
  use Boundary, top_level?: true, check: [in: false, out: false]

  @doc """
  The house human duration — `2h 14m`, `1h`, `35m`, `< 1m` — for any
  informational duration (library cards, status rows, a download's run).
  `format_seconds/1` is the clock-style `H:MM:SS` for player overlays.
  """
  @spec format_human_duration(non_neg_integer() | nil) :: String.t()
  def format_human_duration(seconds) when is_integer(seconds) and seconds >= 3600 do
    hours = div(seconds, 3600)
    minutes = div(rem(seconds, 3600), 60)

    if minutes > 0, do: "#{hours}h #{minutes}m", else: "#{hours}h"
  end

  def format_human_duration(seconds) when is_integer(seconds) and seconds >= 60,
    do: "#{div(seconds, 60)}m"

  def format_human_duration(_seconds), do: "< 1m"

  @doc """
  Formats a number of seconds into a clock-style duration string.

  Returns `"H:MM:SS"` when the duration is an hour or longer, otherwise `"M:SS"`.
  Returns `"0:00"` for nil.

  For human-formatted strings (`2h 14m`), use `format_human_duration/1`.
  """
  def format_seconds(nil), do: "0:00"

  def format_seconds(seconds) when is_number(seconds) do
    total = trunc(seconds)
    hours = div(total, 3600)
    mins = div(rem(total, 3600), 60)
    secs = rem(total, 60)
    pad_secs = String.pad_leading(Integer.to_string(secs), 2, "0")

    if hours > 0 do
      "#{hours}:#{String.pad_leading(Integer.to_string(mins), 2, "0")}:#{pad_secs}"
    else
      "#{mins}:#{pad_secs}"
    end
  end

  @doc """
  Returns the first 8 characters of a UUID for log readability.
  """
  def short_id(uuid) when is_binary(uuid), do: String.slice(uuid, 0, 8)

  @doc """
  The monogram of a name: its first grapheme, uppercased — the one rule
  behind every initial the UI draws (a person's identity tile, an app
  card with no banner). A missing or empty name is `"?"`.
  """
  @spec monogram(String.t() | nil) :: String.t()
  def monogram(name) do
    case String.first(name || "") do
      nil -> "?"
      first -> String.upcase(first)
    end
  end

  @doc """
  The words for a `MediaCentaur.Social.Person` (UIDR-047): "You" for the
  reader's own, else the name the reader sees, else "Unnamed". The one
  place the two words exist.
  """
  @spec person_name(MediaCentaur.Social.Person.t()) :: String.t()
  def person_name(%MediaCentaur.Social.Person{own?: true}), do: "You"

  def person_name(%MediaCentaur.Social.Person{} = person),
    do: MediaCentaur.Social.Person.name(person) || "Unnamed"

  @doc """
  Returns the 4-digit year for a `Date` as a string. `nil` and non-Date
  inputs return `nil`. Used by templates that display only the year
  portion of `entity.date_published`.

      iex> MediaCentaur.Format.year(~D[2008-07-18])
      "2008"
      iex> MediaCentaur.Format.year(nil)
      nil
  """
  @spec year(Date.t() | nil) :: String.t() | nil
  def year(nil), do: nil
  def year(%Date{year: y}), do: Integer.to_string(y)

  @doc """
  A date as its abbreviated month and unpadded day — the calendar
  spelling user copy uses for a date within the year (the watchlist's
  next-release date label, the plan board's calendar verdict). Callers add the
  year when it differs from today's.

      iex> MediaCentaur.Format.month_day(~D[2026-10-03])
      "Oct 3"
  """
  @spec month_day(Date.t()) :: String.t()
  def month_day(%Date{} = date), do: "#{Calendar.strftime(date, "%b")} #{date.day}"

  @doc """
  A tile's or a row's date chip: the day (`Oct 24`) for a date that
  happened or opens, the month (`Dec`) for a release ahead, each with the
  year when it is not `today`'s; nil without a date or a kind. The Search page's
  shelves and the Watchlist page's state block read one chip.
  """
  @spec date_chip(:day | :month | nil, Date.t() | nil, Date.t()) :: String.t() | nil
  def date_chip(_kind, nil, _today), do: nil
  def date_chip(nil, _date, _today), do: nil

  def date_chip(:day, %Date{} = date, today) do
    if date.year == today.year,
      do: month_day(date),
      else: "#{month_day(date)} #{date.year}"
  end

  def date_chip(:month, %Date{} = date, today) do
    month = Calendar.strftime(date, "%b")
    if date.year == today.year, do: month, else: "#{month} #{date.year}"
  end

  @doc """
  Zero-pads a non-negative integer to two digits.

      iex> MediaCentaur.Format.pad2(3)
      "03"
      iex> MediaCentaur.Format.pad2(42)
      "42"
  """
  @spec pad2(non_neg_integer()) :: String.t()
  def pad2(n) when is_integer(n) and n >= 0 and n < 10, do: "0" <> Integer.to_string(n)
  def pad2(n) when is_integer(n) and n >= 0, do: Integer.to_string(n)

  @doc """
  Renders an `SnnEnn` episode label from a season + episode pair. Returns
  `"Season N"` for season-pack pairs (episode is nil) and `""` when both
  are nil.

      iex> MediaCentaur.Format.episode_label(1, 3)
      "S01E03"
      iex> MediaCentaur.Format.episode_label(2, nil)
      "Season 2"
      iex> MediaCentaur.Format.episode_label(nil, nil)
      ""
  """
  @spec episode_label(integer() | nil, integer() | nil) :: String.t()
  def episode_label(nil, nil), do: ""
  def episode_label(season, nil) when is_integer(season), do: "Season #{season}"

  def episode_label(season, episode) when is_integer(season) and is_integer(episode),
    do: "S#{pad2(season)}E#{pad2(episode)}"

  @doc """
  `episode_label/2` followed by the episode's title after a middle dot;
  the bare label when there is no title.

      iex> MediaCentaur.Format.episode_label(1, 3, "Pilot")
      "S01E03 · Pilot"
      iex> MediaCentaur.Format.episode_label(1, 3, nil)
      "S01E03"
  """
  @spec episode_label(integer(), integer(), String.t() | nil) :: String.t()
  def episode_label(season, episode, nil), do: episode_label(season, episode)
  def episode_label(season, episode, title), do: episode_label(season, episode) <> " · " <> title

  @doc """
  The numbers of an episode range, first to last: the one wording of a
  range, which every label of a playable item is built from. A range of
  one is its number.

      iex> MediaCentaur.Format.episode_numbers(6, 1)
      "6"
      iex> MediaCentaur.Format.episode_numbers(6, 2)
      "6–7"
  """
  @spec episode_numbers(integer(), pos_integer() | nil) :: String.t()
  def episode_numbers(first, count) when is_integer(first) and is_integer(count) and count > 1,
    do: "#{first}–#{first + count - 1}"

  def episode_numbers(first, _count) when is_integer(first), do: Integer.to_string(first)

  @doc """
  The label of a playable item of a series, by the episode range it
  covers: what is playing, what Play starts. Not `episode_label/2`, which
  words one wanted episode the way a release name does.

      iex> MediaCentaur.Format.episode_range_label(6, 6, 1)
      "S6 E6"
      iex> MediaCentaur.Format.episode_range_label(6, 6, 2)
      "S6 E6–E7"
  """
  @spec episode_range_label(integer(), integer(), pos_integer() | nil) :: String.t()
  def episode_range_label(season, first, count)
      when is_integer(season) and is_integer(first) and is_integer(count) and count > 1,
      do: "S#{season} E#{first}–E#{first + count - 1}"

  def episode_range_label(season, first, _count) when is_integer(season) and is_integer(first),
    do: "S#{season} E#{first}"

  @doc """
  Formats a byte count for display using **decimal** units (1 GB =
  1,000,000,000 bytes) — the convention torrent indexers and release listings
  report sizes in. One decimal place for GB, whole numbers for MB. Returns
  `nil` for `nil` so callers can `:if` on the result.

  For on-disk / system sizes use a binary (1024-based) formatter instead
  (`StatusHelpers.format_bytes_iec/1`, `Detail.ManagePanel.format_file_size/1`).

      iex> MediaCentaur.Format.format_size_decimal(1_500_000_000)
      "1.5 GB"
      iex> MediaCentaur.Format.format_size_decimal(nil)
      nil
  """
  @spec format_size_decimal(non_neg_integer() | nil) :: String.t() | nil
  def format_size_decimal(nil), do: nil

  def format_size_decimal(bytes) when is_integer(bytes) and bytes >= 1_000_000_000,
    do: "#{Float.round(bytes / 1_000_000_000, 1)} GB"

  def format_size_decimal(bytes) when is_integer(bytes) and bytes >= 1_000_000,
    do: "#{div(bytes, 1_000_000)} MB"

  def format_size_decimal(bytes) when is_integer(bytes), do: "#{bytes} B"

  @doc """
  Formats a `DateTime` as a relative ago string.

  `nil` returns `"never"`. The `:sub_minute` option controls how the first
  minute reads: `:seconds` (default) gives `"<N>s ago"` for activity surfaces
  where seconds-precision is meaningful; `:just_now` collapses the whole first
  minute to `"just now"` where sub-minute precision is noise. Minute, hour, day and
  week (from seven days) granularity is identical either way. `:now` pins the reference time
  (defaults to the current time).

      iex> dt = DateTime.add(DateTime.utc_now(), -90, :second)
      iex> MediaCentaur.Format.relative_ago(dt)
      "1m ago"
  """
  @spec relative_ago(DateTime.t() | nil, keyword()) :: String.t()
  def relative_ago(at, opts \\ [])
  def relative_ago(nil, _opts), do: "never"

  def relative_ago(%DateTime{} = at, opts) do
    seconds = DateTime.diff(Keyword.get_lazy(opts, :now, &DateTime.utc_now/0), at, :second)

    cond do
      seconds < 60 -> sub_minute_label(Keyword.get(opts, :sub_minute, :seconds), seconds)
      seconds < 3600 -> "#{div(seconds, 60)}m ago"
      seconds < 86_400 -> "#{div(seconds, 3600)}h ago"
      seconds < 7 * 86_400 -> "#{div(seconds, 86_400)}d ago"
      true -> "#{div(seconds, 7 * 86_400)}w ago"
    end
  end

  defp sub_minute_label(:just_now, _seconds), do: "just now"
  defp sub_minute_label(:seconds, seconds), do: "#{seconds}s ago"

  @doc """
  Formats a future `DateTime` as a human-readable countdown:

      iex> dt = DateTime.add(DateTime.utc_now(), 2 * 3600 + 15 * 60, :second)
      iex> MediaCentaur.Format.relative_in(dt)
      "in 2h 15m"

  - `nil` → `"unknown"`
  - Past / now → `"any moment now"` (the scheduler is about to fire)
  - `< 60s` → `"in <N>s"`
  - `< 1h` → `"in <N>m"` (minute granularity)
  - `< 24h` → `"in <H>h <M>m"` (or just `"in <H>h"` when minutes are zero)
  - `≥ 24h` → `"in <D>d <H>h"` (or just `"in <D>d"` when hours are zero)

  `:now` pins the reference time (defaults to the current time).
  """
  @spec relative_in(DateTime.t() | nil, keyword()) :: String.t()
  def relative_in(at, opts \\ [])
  def relative_in(nil, _opts), do: "unknown"

  def relative_in(%DateTime{} = at, opts) do
    # Millisecond precision + ceil — without this, computing the diff
    # immediately after `DateTime.add(now, 45, :second)` rounds *down*
    # to 44s because microsecond-level latency is shaved off when
    # truncating to seconds.
    ms = DateTime.diff(at, Keyword.get_lazy(opts, :now, &DateTime.utc_now/0), :millisecond)
    seconds = div(ms + 999, 1000)

    cond do
      seconds <= 0 -> "any moment now"
      seconds < 60 -> "in #{seconds}s"
      seconds < 3600 -> "in #{ceil_div(seconds, 60)}m"
      seconds < 86_400 -> "in #{hours_minutes(seconds)}"
      true -> "in #{days_hours(seconds)}"
    end
  end

  @doc """
  How long ago `from` was, as a bare duration at its coarsest whole unit —
  the "for 3h" beside a state, where "3h ago" would misread as an event.

      iex> MediaCentaur.Format.elapsed(~U[2026-09-04 09:30:00Z], ~U[2026-09-04 12:00:00Z])
      "2h"
  """
  @spec elapsed(DateTime.t(), DateTime.t()) :: String.t()
  def elapsed(%DateTime{} = from, %DateTime{} = now) do
    seconds = max(DateTime.diff(now, from, :second), 0)

    cond do
      seconds < 60 -> "#{seconds}s"
      seconds < 3600 -> "#{div(seconds, 60)}m"
      seconds < 86_400 -> "#{div(seconds, 3600)}h"
      true -> "#{div(seconds, 86_400)}d"
    end
  end

  defp ceil_div(value, divisor), do: div(value + divisor - 1, divisor)

  defp hours_minutes(seconds) do
    # Ceil to the minute so a 2h 14m 30s diff reads "in 2h 15m", not "in 2h 14m".
    total_minutes = ceil_div(seconds, 60)
    hours = div(total_minutes, 60)
    minutes = rem(total_minutes, 60)

    if minutes == 0 do
      "#{hours}h"
    else
      "#{hours}h #{minutes}m"
    end
  end

  defp days_hours(seconds) do
    # Ceil to the hour so a 2d 4h 30m diff reads "in 2d 5h".
    total_hours = ceil_div(seconds, 3600)
    days = div(total_hours, 24)
    hours = rem(total_hours, 24)

    if hours == 0 do
      "#{days}d"
    else
      "#{days}d #{hours}h"
    end
  end
end
