defmodule MediaCentaur.Acquisition.AutoGrabSettings do
  @moduledoc """
  The global auto-grab defaults, and the one place they are written.

  Global defaults live in `Settings.Entry` rows under the `auto_grab.*`
  key namespace; `put/2` is their only writer and refuses a field it does
  not own, an enum value it does not list, or an integer off its ladder.
  A title's own lower-quality acceptance lives in
  `Acquisition.TitleDownloadParams`, resolved here by
  `effective_min_quality/1`.

  There is no grab mode here. Whether a title auto-grabs is its rung
  (`Watchlist.TitleIntent.grabs?/1`); whether the plan commits alone is
  the person's planning mode (`Settings.Preferences.PlanningMode`).

  Built-in fallback values:
  - max quality: `"uhd_4k"`
  - pack fit: 75 %
  - size preference: `"fidelity"` (ADR-061)

  The floor is fixed at 1080p (`floor/0`); there is no patience window
  (UIDR-041 §6). Below the floor a release is taken only under a title's
  acceptance (ADR-063 §2).
  """

  alias MediaCentaur.Settings

  @keys [
    "auto_grab.default_max_quality",
    "auto_grab.pack_min_fit",
    "auto_grab.size_preference"
  ]

  @floor "hd_1080p"
  @pack_fit_ladder Enum.to_list(5..100//5)

  @builtin_defaults %{
    default_max_quality: "uhd_4k",
    # Grab a season/series pack only when you want at least this % of the
    # episodes it lands (`wanted-in-span / span-total`). Below it, the
    # pack is a one-click offer, not an auto-grab — so picking one episode
    # never pulls the whole series. "Most of the span" default.
    pack_min_fit: 75,
    # Which within-tier source ladder ranks releases (ADR-061):
    # "fidelity" (remux first) or "space" (compact encodes first).
    size_preference: "fidelity"
  }

  @allowed %{
    default_max_quality: ~w(uhd_4k hd_1080p),
    size_preference: ~w(fidelity space),
    pack_min_fit: @pack_fit_ladder
  }

  @storage_key %{
    default_max_quality: "auto_grab.default_max_quality",
    size_preference: "auto_grab.size_preference",
    pack_min_fit: "auto_grab.pack_min_fit"
  }

  defstruct Map.to_list(@builtin_defaults)

  @type quality :: String.t()
  @type field :: :default_max_quality | :size_preference | :pack_min_fit
  @type t :: %__MODULE__{
          default_max_quality: quality(),
          pack_min_fit: non_neg_integer(),
          size_preference: String.t()
        }

  @doc "Loads global defaults from Settings, applying built-in fallbacks for missing keys."
  @spec load() :: t()
  def load do
    entries = Settings.get_by_keys(@keys)

    %__MODULE__{
      default_max_quality:
        read(entries, "auto_grab.default_max_quality", @builtin_defaults.default_max_quality),
      pack_min_fit: read(entries, "auto_grab.pack_min_fit", @builtin_defaults.pack_min_fit),
      size_preference: read(entries, "auto_grab.size_preference", @builtin_defaults.size_preference)
    }
  end

  @doc """
  The automatic floor. Below it a release is taken only under a title's
  own lower-quality acceptance (ADR-063 §2). Fixed, not a setting: the
  policy is "the best available now, then down the ladder" (UIDR-041 §6).
  """
  @spec floor() :: quality()
  def floor, do: @floor

  @doc "A title's effective floor: its lower-quality acceptance when it has one, else `floor/0`."
  @spec effective_min_quality(String.t() | nil) :: quality()
  def effective_min_quality(nil), do: @floor
  def effective_min_quality(value) when is_binary(value), do: value

  @doc """
  What an automatic choice may take and how it ranks, for a plan's or a
  pursuit's `criteria` map: the quality bounds and the size preference.
  A `"min_quality"` in the criteria is the title's lower-quality
  acceptance (ADR-063 §2) and a `"max_quality"` its cap; without them
  the floor and the default maximum apply. The one reading, so a plan
  and the download it becomes cannot disagree about the bounds.
  """
  @spec release_prefs(map() | nil, t()) :: %{
          min_quality: quality(),
          max_quality: quality(),
          size_preference: String.t()
        }
  def release_prefs(criteria, %__MODULE__{} = settings) do
    criteria = criteria || %{}

    %{
      min_quality: effective_min_quality(Map.get(criteria, "min_quality")),
      max_quality: Map.get(criteria, "max_quality") || settings.default_max_quality,
      size_preference: settings.size_preference
    }
  end

  @doc "The stepper ladder for `pack_min_fit`: 5–100 in steps of 5."
  @spec pack_fit_ladder() :: [pos_integer()]
  def pack_fit_ladder, do: @pack_fit_ladder

  @doc """
  The one write for a global auto-grab default. Refuses a field it does
  not own, an enum value it does not list, or an integer off the ladder.
  """
  @spec put(atom(), term()) :: :ok | {:error, :invalid}
  def put(field, value) when is_map_key(@allowed, field) do
    if value in Map.fetch!(@allowed, field) do
      Settings.find_or_create_entry!(%{key: Map.fetch!(@storage_key, field), value: %{"value" => value}})
      :ok
    else
      {:error, :invalid}
    end
  end

  def put(_field, _value), do: {:error, :invalid}

  defp read(entries, key, default) do
    case Map.get(entries, key) do
      %{value: %{"value" => value}} -> value
      _ -> default
    end
  end
end
