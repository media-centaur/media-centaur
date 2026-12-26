defmodule MediaCentaur.Pipeline.Stages.FetchMetadata do
  @moduledoc """
  Pipeline stage 3: reads the matched title's TMDB details and assembles
  a structured metadata map using `TMDB.Mapper`.

  Import is first contact when the library does not hold the title and
  a read of `TMDB.Store` otherwise (ADR-071). A title the library owns
  needs no credits — the entity exists and this file only links to it —
  so the stored copy serves without a request; a new one is fetched
  whole through `Store.fetch_full/2`, credits included, and that answer
  becomes (or refreshes) the stored record. A season is fetched whole
  (`Store.fetch_full_season/3`) for an episode the library does not
  hold, because its guest stars are the episode's credits; a held
  episode, or an extra with no episode, reads the stored season. The
  collection detail is the one request the stage still makes itself
  (a collection is not a store identity; see `collection-identity`).

  The metadata map contains everything Library.Inbound needs to create
  entities, images, identifiers, and TV hierarchy — but does not itself
  touch the database.

  ## Metadata structure

  All cases include:
  - `entity_type` — `:movie`, `:tv_series`, or `:movie_series`
  - `entity_attrs` — attribute map for the top-level entity
  - `images` — list of `%{role, url, extension}` maps (no owner IDs)
  - `identifier` — `%{source, external_id}` for the entity's TMDB identifier

  Movie in collection adds:
  - `child_movie` — `%{attrs, images, identifier, position}`

  TV adds:
  - `season` — `%{season_number, name, episode_list, episode}`
    where `episode` is `%{attrs, images}`

  Extra adds:
  - `extra` — `%{name, content_url, season_number}`
  """
  require MediaCentaur.Log, as: Log

  alias MediaCentaur.EpisodeMapping.{Artifact, Engine, Spine, SpineNode}
  alias MediaCentaur.Library.ExternalIds
  alias MediaCentaur.Parser
  alias MediaCentaur.Pipeline.Payload
  alias MediaCentaur.TMDB.{Client, Mapper, Store}

  @behaviour MediaCentaur.Pipeline.Stage

  @spec run(Payload.t()) :: {:ok, Payload.t()} | {:error, term()}
  @impl true
  def run(%Payload{tmdb_type: tmdb_type, parsed: parsed} = payload) do
    # Extras resolve media type from the parsed season; everything else uses
    # the search-determined tmdb_type (which handles :unknown → :movie/:tv).
    fetch_type =
      if parsed.type == :extra, do: Parser.effective_media_type(parsed), else: tmdb_type

    case fetch_metadata(payload, fetch_type) do
      {:ok, metadata} ->
        emit_enriched(metadata)
        {:ok, %{payload | metadata: metadata}}

      {:error, reason} ->
        {:error, reason}
    end
  end

  # Announces a successful enrichment with the *resolved title* — the Status
  # page's metadata-activity feed retains these (the stage wrapper's telemetry
  # only carries the file path). A movie landing in a collection reads as the
  # movie, not the collection, since that's what the user recognises.
  defp emit_enriched(metadata) do
    {kind, title} = enriched_identity(metadata)

    :telemetry.execute(
      [:media_centaur, :metadata, :enriched],
      %{system_time: System.system_time()},
      %{kind: kind, title: title, year: enriched_year(metadata)}
    )
  end

  defp enriched_identity(%{child_movie: %{attrs: %{name: name}}}), do: {:movie, name}
  defp enriched_identity(%{entity_type: type, entity_attrs: attrs}), do: {type, attrs[:name]}

  defp enriched_year(%{child_movie: %{attrs: %{date_published: %Date{year: year}}}}), do: year
  defp enriched_year(%{entity_attrs: %{date_published: %Date{year: year}}}), do: year
  defp enriched_year(_metadata), do: nil

  # ---------------------------------------------------------------------------
  # Movie
  # ---------------------------------------------------------------------------

  defp fetch_metadata(%Payload{tmdb_id: tmdb_id, parsed: parsed} = _payload, :movie) do
    with {:ok, data} <- title_payload({tmdb_id, :movie}) do
      case data["belongs_to_collection"] do
        %{"id" => collection_id} ->
          fetch_movie_in_collection(tmdb_id, data, parsed, collection_id)

        _ ->
          build_standalone_movie(tmdb_id, data, parsed)
      end
    end
  end

  # ---------------------------------------------------------------------------
  # TV
  # ---------------------------------------------------------------------------

  defp fetch_metadata(%Payload{tmdb_id: tmdb_id} = payload, :tv) do
    with {:ok, data} <- title_payload({tmdb_id, :tv_series}) do
      build_tv(tmdb_id, data, payload)
    end
  end

  # The store's copy for a title the library owns; TMDB's whole answer,
  # credits included, for one it does not. The store logs which.
  defp title_payload({tmdb_id, media_type} = ref) do
    if is_nil(ExternalIds.find_by_external_id(media_type, to_string(tmdb_id))) do
      Store.fetch_full(ref)
    else
      with {:ok, %{payload: payload}} <- Store.ensure(ref), do: {:ok, payload}
    end
  end

  # The stored season for an extra (no episode) or an episode the library
  # already holds; the whole season, guest stars included, for a new one.
  defp season_payload(tmdb_id, %{season: season_number, episode: nil}),
    do: stored_season(tmdb_id, season_number)

  defp season_payload(tmdb_id, %{season: season_number, episode: episode_number}) do
    case ExternalIds.find_present_episode(to_string(tmdb_id), season_number, episode_number) do
      {:ok, _file_path} -> stored_season(tmdb_id, season_number)
      :not_found -> Store.fetch_full_season(tmdb_id, season_number)
    end
  end

  defp stored_season(tmdb_id, season_number) do
    with {:ok, %{payload: payload}} <- Store.ensure_season(tmdb_id, season_number),
         do: {:ok, payload}
  end

  defp build_standalone_movie(tmdb_id, data, parsed) do
    entity_attrs = Mapper.movie_attrs(tmdb_id, data, parsed.file_path)
    images = build_images(data)

    metadata = %{
      entity_type: :movie,
      entity_attrs: entity_attrs,
      images: images,
      identifier: %{source: "tmdb", external_id: to_string(tmdb_id)},
      child_movie: nil,
      season: nil,
      extra: build_extra(parsed)
    }

    Log.info(:pipeline, "mapped movie metadata — tmdb:#{tmdb_id} \"#{data["title"]}\"")
    {:ok, metadata}
  end

  # ---------------------------------------------------------------------------
  # Movie in collection
  # ---------------------------------------------------------------------------

  defp fetch_movie_in_collection(tmdb_id, movie_data, parsed, collection_id) do
    {collection_attrs, collection_images, position} =
      case Client.get_collection(collection_id) do
        {:ok, collection_data} ->
          {
            Mapper.movie_series_attrs(collection_id, collection_data),
            build_images(collection_data),
            determine_position(collection_data["parts"], tmdb_id)
          }

        {:error, _reason} ->
          # Carry the collection's TMDB id even on fetch failure, so
          # `Library.Inbound` writes the `tmdb_collection` ExternalId. Without
          # it the MovieSeries is un-findable (the next movie mints a duplicate)
          # and un-repairable (image-repair skips owners with no tmdb id). The
          # missing artwork is recovered later by the link-time backfill.
          {
            %{
              type: :movie_series,
              tmdb_id: to_string(collection_id),
              name: movie_data["belongs_to_collection"]["name"]
            },
            [],
            0
          }
      end

    # Library Schema v2 Phase 2 Task I — file_path no longer rides on the
    # child movie attrs; it's added at the event level by
    # `Pipeline.Stages.Ingest`, then linked to the leaf's WatchedFile by
    # `Library.Inbound.link_file/2`. The child uses the same mapping as a
    # standalone movie — a hand-built subset here once dropped
    # cast/crew/status/genres on every collection child.
    child_attrs =
      tmdb_id
      |> Mapper.movie_attrs(movie_data, nil)
      |> Map.put(:position, position)

    metadata = %{
      entity_type: :movie_series,
      entity_attrs: collection_attrs,
      images: collection_images,
      identifier: %{source: "tmdb_collection", external_id: to_string(collection_id)},
      child_movie: %{
        attrs: child_attrs,
        images: build_images(movie_data),
        identifier: %{source: "tmdb", external_id: to_string(tmdb_id)}
      },
      season: nil,
      extra: build_extra(parsed)
    }

    Log.info(
      :pipeline,
      "mapped collection metadata for tmdb:#{tmdb_id} in collection #{collection_id}"
    )

    {:ok, metadata}
  end

  # Where a TV file belongs is decided by `EpisodeMapping.Engine.place/3`,
  # never here (ADR-086): the file links to the episode its name claims
  # when that episode is on TMDB's list and neither its length nor its
  # title contradicts it, and is parked in the episode-mapping queue
  # otherwise. This stage only gathers what the engine reads: the claims
  # from the name, the file's duration, and the claimed season's episode
  # list. A bonus feature belongs to the series itself and has no
  # position.
  #
  # A name with an episode and no season (a fansub release name) takes
  # the season the show's season count implies — season 1 on a
  # one-season show, none otherwise (`Parser.implied_season/1`) — which
  # is the season fetched here and the one the engine judges.
  defp build_tv(tmdb_id, data, %Payload{parsed: %{type: :extra} = parsed}) do
    season = if parsed.season, do: season_payload(tmdb_id, parsed)
    build_ingest_metadata(tmdb_id, data, parsed, season)
  end

  defp build_tv(tmdb_id, data, %Payload{parsed: parsed, duration_seconds: duration_seconds}) do
    claimed = Parser.with_implied_season(parsed, data["number_of_seasons"])
    season = claimed_season(tmdb_id, data, claimed)

    artifact = %Artifact{
      id: parsed.file_path,
      claimed_season: parsed.season,
      claimed_episode: parsed.episode,
      claimed_last_episode: parsed.last_episode,
      claimed_title: parsed.episode_title,
      claimed_year: parsed.year,
      duration_seconds: duration_seconds
    }

    case Engine.place(spine(claimed, season, data), artifact, data["number_of_seasons"]) do
      {:link, {season_number, episode_number}} ->
        placed = %{parsed | season: season_number, episode: episode_number}
        build_ingest_metadata(tmdb_id, data, placed, season)

      {:queue, reason} ->
        build_divert_metadata(tmdb_id, data, parsed, reason)
    end
  end

  # The claimed season's episode list: `{:ok, payload}`, `{:error, _}`
  # when TMDB could not be read, `:unlisted` when the show's own season
  # list has no such season (nothing to fetch), and `nil` when the name
  # claims no season or no episode. A trimmed `data` (a TV detail without
  # `seasons`) cannot say a season is unlisted, so the fetch decides.
  defp claimed_season(_tmdb_id, _data, %{season: nil}), do: nil
  defp claimed_season(_tmdb_id, _data, %{episode: nil}), do: nil

  defp claimed_season(tmdb_id, data, %{season: season} = claimed) do
    case tmdb_season_numbers(data) do
      [] ->
        season_payload(tmdb_id, claimed)

      season_numbers ->
        if season in season_numbers, do: season_payload(tmdb_id, claimed), else: :unlisted
    end
  end

  # What the engine judges against. When the season's episode list could
  # not be read, the show's own season entry still says how many episodes
  # it has: a spine of bare numbers, enough to refuse a number past the
  # end. With neither, the spine is `:unknown` and the file links on its
  # name, as it would with TMDB down for any other reason.
  defp spine(claimed, {:ok, season_payload}, _data),
    do: Spine.season_nodes(claimed.season, season_payload, MapSet.new())

  defp spine(claimed, {:error, _reason}, data) do
    data
    |> Map.get("seasons", [])
    |> Enum.find(&(&1["season_number"] == claimed.season))
    |> case do
      %{"episode_count" => count} when is_integer(count) and count > 0 ->
        for episode <- 1..count, do: %SpineNode{season: claimed.season, episode: episode}

      _no_count ->
        :unknown
    end
  end

  defp spine(_claimed, _unlisted_or_no_claim, _data), do: []

  defp tmdb_season_numbers(data) do
    data
    |> Map.get("seasons", [])
    |> Enum.map(& &1["season_number"])
    |> Enum.reject(&is_nil/1)
  end

  defp build_ingest_metadata(tmdb_id, data, parsed, season_result) do
    entity_attrs = Mapper.tv_attrs(tmdb_id, data)
    images = build_images(data)

    season =
      case season_result do
        {:ok, season_data} -> build_season(season_data, parsed)
        {:error, _reason} -> build_minimal_season(parsed)
        nil -> nil
      end

    metadata = %{
      entity_type: :tv_series,
      entity_attrs: entity_attrs,
      images: images,
      identifier: %{source: "tmdb", external_id: to_string(tmdb_id)},
      child_movie: nil,
      season: season,
      extra: build_extra(parsed),
      divert: nil
    }

    Log.info(:pipeline, "mapped TV metadata — tmdb:#{tmdb_id} \"#{data["name"]}\"")
    {:ok, metadata}
  end

  # No phantom season; the file is parked in the episode-mapping queue by
  # `Pipeline.Stages.Ingest`, which reads this `divert` payload. The series
  # entity is still created (no season/episode, no file link).
  defp build_divert_metadata(tmdb_id, data, parsed, reason) do
    metadata = %{
      entity_type: :tv_series,
      entity_attrs: Mapper.tv_attrs(tmdb_id, data),
      images: build_images(data),
      identifier: %{source: "tmdb", external_id: to_string(tmdb_id)},
      child_movie: nil,
      season: nil,
      extra: build_extra(parsed),
      divert: %{
        tmdb_id: tmdb_id,
        series_title: data["name"],
        claimed_season: parsed.season,
        claimed_episode: parsed.episode,
        claimed_title: parsed.episode_title,
        claimed_year: parsed.year
      }
    }

    Log.info(
      :pipeline,
      "diverted TV file to episode mapping — tmdb:#{tmdb_id}, name claims " <>
        "season #{inspect(parsed.season)}, episode #{inspect(parsed.episode)}: #{inspect(reason)}"
    )

    {:ok, metadata}
  end

  defp build_season(season_data, parsed) do
    episodes = season_data["episodes"] || []

    # Library Schema v2 Phase 2 Task I — file_path no longer rides on
    # the episode attrs; it's added at the event level by
    # `Pipeline.Stages.Ingest` and linked to the Episode's WatchedFile
    # by `Library.Inbound.link_file/2`.
    episode =
      if parsed.episode do
        tmdb_episode = Enum.find(episodes, &(&1["episode_number"] == parsed.episode))

        episode_attrs = Mapper.episode_attrs(season_data, parsed.episode)
        episode_images = build_episode_images(tmdb_episode)

        %{episode_count: 1, attrs: episode_attrs, images: episode_images}
      end

    %{
      season_number: season_data["season_number"],
      name: season_data["name"],
      episode_list: Mapper.episode_list(season_data),
      episode: episode
    }
  end

  defp build_minimal_season(parsed) do
    episode =
      if parsed.episode do
        %{
          episode_count: 1,
          attrs: %{
            episode_number: parsed.episode,
            name: nil,
            description: nil,
            duration_seconds: nil
          },
          images: []
        }
      end

    %{
      season_number: parsed.season,
      name: "Season #{parsed.season}",
      episode_list: [],
      episode: episode
    }
  end

  # ---------------------------------------------------------------------------
  # Helpers
  # ---------------------------------------------------------------------------

  defp build_images(data), do: Mapper.image_list(data)

  defp build_episode_images(nil), do: []

  defp build_episode_images(tmdb_episode) do
    if tmdb_episode["still_path"] do
      [%{role: "thumb", url: Mapper.image_url(tmdb_episode["still_path"], :original), extension: "jpg"}]
    else
      []
    end
  end

  defp build_extra(%{type: :extra, title: title, file_path: file_path, season: season}) do
    %{name: title, content_url: file_path, season_number: season}
  end

  defp build_extra(_parsed), do: nil

  defp determine_position(nil, _tmdb_id), do: 0

  defp determine_position(parts, tmdb_id) do
    tmdb_id_int = if is_binary(tmdb_id), do: String.to_integer(tmdb_id), else: tmdb_id

    case Enum.find_index(parts, fn part -> part["id"] == tmdb_id_int end) do
      nil -> length(parts)
      index -> index
    end
  end
end
