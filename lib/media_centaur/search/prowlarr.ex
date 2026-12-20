defmodule MediaCentaur.Search.Prowlarr do
  @moduledoc """
  Release search and grab backed by the Prowlarr indexer aggregator API.

  Prowlarr API reference: https://prowlarr.com/docs/api/

  ## Endpoints used

  | Operation | Method + path           | Notes                              |
  |-----------|-------------------------|------------------------------------|
  | Search    | `GET  /api/v1/search`   | params: `query`, `type`, `categories` |
  | Grab      | `POST /api/v1/search`   | body: `{guid, indexerId}`          |

  ## Gotcha — grab is NOT `/api/v1/release`

  Sonarr and Radarr expose their grab endpoint at `POST /api/v1/release`.
  Prowlarr does not. Prowlarr's grab is `POST /api/v1/search` with the
  release as the JSON body. Posting to `/api/v1/release` returns HTTP 405
  Method Not Allowed. Easy mistake from muscle memory — don't repeat it.

  ## Gotcha — the generic search type honours only `q`

  Each indexer declares its supported parameters, readable at
  `GET /api/v1/indexer/<id>` as `searchParams` / `movieSearchParams` /
  `tvSearchParams`. Under `type=search` that list is just `["q"]`, and
  **Prowlarr ignores unknown query params silently** — so a parameter it
  does not support is indistinguishable from one you never sent. We used
  to send `year`, which did nothing: `year=1850` returns results
  identical to no year at all. The year only ever narrowed anything as a
  literal token inside `q`, which is why a release tagged 2020 was
  invisible to a query containing 2021.

  `categories` **is** honoured, and it is the lever that matters. An
  unfiltered movie query spends the indexer's result page on anime, TV,
  ebooks, comics and music that merely share a word with the title;
  filtering to the movie category cut one observed search from 134
  results to 49 with no true match lost.

  Do not reach for `limit` to fix truncation. Indexers advertise a
  `limitsMax` (100 is typical) and Prowlarr pages upstream to satisfy a
  larger one, so raising it multiplies requests against indexers that
  rate-limit and back off. Narrow with `categories` instead.

  ## Searching by id — in the query, on a typed search

  The aggregated endpoint **drops an `imdbId` or `tvdbId` parameter**: a
  deliberately wrong `imdbId` returns byte-identical results to the
  correct one, with the indexer healthy before and after. Same shape as
  the `year` finding — accepted, silently discarded.

  It does search by id when the id is written into the query in
  Prowlarr's own syntax and the search is typed (measured 2026-12-20,
  one Newznab indexer, one film):

  | Sent | Came back |
  |---|---|
  | `query={ImdbId:tt…}`, `type=movie` | 30 results, all 30 carrying the film's id, 3 under a name the title terms did not return |
  | `query={ImdbId:tt…}`, `type=search` | nothing, and the indexer backed off |
  | `query=tt…`, `type=search` | nothing |
  | the film's title | 34 results, 27 carrying the film's id |
  | the film's original title, in its own non-Latin script | nothing |

  So `search/2` sends an id term (`SearchTerms.id_term?/1`) in the movie
  category as `type=movie`, and everything else as `type=search`. Not
  measured: a series searched by `{TvdbId:…}` on `type=tvsearch`, and
  how an indexer with no id-search capability answers the movie id
  search — the title terms are searched alongside it for that case.

  The endpoint also gives us ids on the way back:
  every result carries `imdbId` / `tmdbId` / `tvdbId` as integers (`0`
  meaning absent, IMDb without its `tt` prefix). `SearchResult` captures
  them and `Search.TitleMatcher` settles identity by comparison rather
  than by parsing the release name — exact where parsing is a heuristic,
  and free. Newznab indexers populate them; public torrent indexers
  largely do not, so the title path remains the fallback.

  ## What Prowlarr does NOT expose

  Prowlarr is a search aggregator: once it forwards a grab to a download
  client, it has nothing more to say about that download. There is no
  `/api/v1/queue` endpoint. Active download progress lives on the
  download client itself (qBittorrent, Transmission, …) and is read
  through `MediaCentaur.Downloads.DownloadClient`.

  ## Configuration

  Reads from `MediaCentaur.Settings.Config`:

    * `:prowlarr_url`     — base URL, e.g. `http://localhost:9696`
    * `:prowlarr_api_key` — sent as `x-api-key` header

  The HTTP client is built from the current settings on every call, so a
  saved URL or key is live immediately.

  ## Testing

  Pass an explicit `client` argument to inject a `Req.Test` stub. Stubs
  MUST assert on `conn.method` and `conn.request_path` — earlier tests
  did not, which let the `/api/v1/release` bug ship.
  """

  require MediaCentaur.Log, as: Log

  alias MediaCentaur.Settings.Config
  alias MediaCentaur.Search.ProwlarrAvailability
  alias MediaCentaur.Search.SearchResult
  alias MediaCentaur.Search.SearchTerms

  @doc "A Req client for Prowlarr, built from the configured URL and key."
  def default_client, do: build_client()

  # Prowlarr's /api/v1/search fans out to every configured indexer in
  # real time. With 6+ indexers (especially when one is a meta-aggregator
  # like Knaben that does its own fan-out) the tail can run past 30s
  # even on a healthy host. The client default must survive that.
  # Lightweight calls (ping) override per-call when fast failure is
  # appropriate. Retries are off everywhere — if the user wants to
  # retry, they'll click again.
  @search_timeout_ms 60_000
  @ping_timeout_ms 5_000

  defp build_client do
    url = Config.get(:prowlarr_url)
    api_key = MediaCentaur.Secret.expose(Config.get(:prowlarr_api_key))

    # An unconfigured URL or key is left out rather than sent as nil; the
    # request then fails at the transport, and `Acquisition.available?/0`
    # keeps callers from getting this far in the first place.
    MediaCentaur.HttpClient.new(
      __MODULE__,
      [upstream: :prowlarr, receive_timeout: @search_timeout_ms, retry: false] ++
        if(is_binary(url) and url != "", do: [base_url: url], else: []) ++
        if(api_key, do: [headers: [{"x-api-key", api_key}]], else: [])
    )
  end

  @doc """
  Lightweight connectivity + auth probe. Hits `GET /api/v1/system/status`,
  which returns 200 immediately when the URL is reachable and the api key
  is valid. Used by the Settings → *Test connection* button — never call
  `search/2` for connectivity testing, since search performs a live
  indexer fan-out and can take 30s+ on a healthy host.
  """
  @spec ping(Req.Request.t()) :: :ok | {:error, term()}
  def ping(client \\ default_client()) do
    case Req.get(client, url: "/api/v1/system/status", receive_timeout: @ping_timeout_ms) do
      {:ok, %{status: 200}} ->
        :ok

      {:ok, %{status: status, body: body}} ->
        Log.warning(:acquisition, "prowlarr ping failed — status=#{status}")
        {:error, {:http_error, status, body}}

      {:error, reason} ->
        Log.warning(:acquisition, "prowlarr ping error — #{inspect(reason)}")
        {:error, reason}
    end
  end

  def search(query, opts \\ [], client \\ default_client()) do
    params = [query: query, type: search_type(query, opts)] ++ maybe_categories(opts)
    Log.info(:acquisition, "prowlarr search — #{query}")

    result =
      case Req.get(client, url: "/api/v1/search", params: params) do
        {:ok, %{status: 200, body: results}} when is_list(results) ->
          search_results = Enum.map(results, &SearchResult.from_prowlarr/1)
          Log.info(:acquisition, "prowlarr found #{length(search_results)} results for #{query}")
          {:ok, search_results}

        {:ok, %{status: status, body: body}} ->
          Log.warning(
            :acquisition,
            "prowlarr search failed — status=#{status} body=#{inspect(body)}"
          )

          {:error, {:http_error, status, body}}

        {:error, reason} ->
          # Req returned `{:error, _}` — the indexer was unreachable (timeout,
          # refused, DNS). That is transient external-dependency connectivity, not
          # an application fault, so it stays in the console but mints no `:log`
          # incident (`mc_incident: :skip`) — the same treatment as the download
          # client's connectivity. A persistent indexer *misconfiguration* surfaces
          # via the non-200 "prowlarr search failed — status=" path above, which
          # still mints.
          Log.warning(:acquisition, "prowlarr search error — #{inspect(reason)}", mc_incident: :skip)

          {:error, reason}
      end

    ProwlarrAvailability.observe_request(result)
    result
  end

  def grab(result, client \\ default_client())

  def grab(%{indexer_id: nil} = result, _client) do
    # Prowlarr's /api/v1/search requires a non-null integer indexerId;
    # posting null returns an opaque .NET "could not be converted to
    # System.Int32" validation error. Refuse with a clear reason so the
    # caller degrades to seeking instead of logging that noise. Reaches here
    # for plan units assigned before assigned_indexer_id was persisted.
    Log.warning(:acquisition, "prowlarr grab skipped — missing indexer id — #{result.title}")
    {:error, :missing_indexer_id}
  end

  def grab(result, client) do
    Log.info(:acquisition, "prowlarr grab — #{result.title}")

    payload = %{"guid" => result.guid, "indexerId" => result.indexer_id}

    outcome =
      case Req.post(client, url: "/api/v1/search", json: payload) do
        {:ok, %{status: 200}} ->
          Log.info(:acquisition, "prowlarr grab submitted — #{result.title}")
          :ok

        {:ok, %{status: status, body: body}} ->
          {:error, {:http_error, status, body}}

        {:error, reason} ->
          {:error, reason}
      end

    log_grab_failure(outcome, result)
    ProwlarrAvailability.observe_grab(outcome, result.protocol)
    outcome
  end

  # One line per failed grab, at the severity its class calls for; callers
  # act on `grab_failure/1` and do not log the failure again.
  #
  #   * `:outage` — owned by the `:prowlarr` / hand-off availability fault
  #     (`ProwlarrAvailability`), so console-only.
  #   * `:release_not_cached` — the caller searches again; nothing is wrong.
  #   * `:refused` — Prowlarr refused this release for a reason no
  #     subsystem owns: a warning that reaches incidents.
  defp log_grab_failure(:ok, _result), do: :ok

  defp log_grab_failure({:error, reason}, result) do
    case grab_failure(reason) do
      :outage ->
        Log.warning(:acquisition, "prowlarr grab held — #{result.title} — #{inspect(reason)}",
          mc_incident: :skip
        )

      :release_not_cached ->
        Log.info(
          :acquisition,
          "prowlarr grab — Prowlarr no longer holds #{result.title} (restarted since the search)"
        )

      :refused ->
        Log.warning(:acquisition, "prowlarr grab refused — #{result.title} — #{inspect(reason)}")
    end
  end

  @doc """
  What a `grab/1` error is about — the one classification its callers act on
  and its log line reads:

    * `:outage` — the infrastructure: Prowlarr could not be reached, or it
      answered that it cannot hand the release to the download client. The
      caller holds the grab until the availability probe says it can answer.
    * `:release_not_cached` — Prowlarr no longer holds the release in the
      cache of search results it grabs from (it restarted since the search).
      The caller searches again.
    * `:refused` — any other answer: a 4xx, a 5xx about the release, a
      result with no indexer id. The retry loop charges an attempt for it,
      so a release Prowlarr keeps refusing is paced by the attempt ladder
      instead of retried at the probe cadence.
  """
  @spec grab_failure(term()) :: :outage | :release_not_cached | :refused
  def grab_failure({:http_error, _status, %{"description" => description}} = reason)
      when is_binary(description) do
    cond do
      download_client_unavailable?(reason) -> :outage
      String.contains?(description, "Couldn't find requested release in cache") -> :release_not_cached
      true -> :refused
    end
  end

  def grab_failure({:http_error, _status, _body}), do: :refused
  def grab_failure({:http_error, _status}), do: :refused
  def grab_failure(:missing_indexer_id), do: :refused
  def grab_failure(_transport_error), do: :outage

  @doc """
  Whether a `grab/1` error is specifically Prowlarr failing to hand the
  release to the download client — the one outage where the fix is on
  the client side, not Prowlarr's. Read off the exception name Prowlarr
  puts in its error body.
  """
  @spec download_client_unavailable?(term()) :: boolean()
  def download_client_unavailable?({:http_error, status, %{"description" => description}})
      when status >= 500 and is_binary(description),
      do: String.contains?(description, "DownloadClientUnavailableException")

  def download_client_unavailable?(_reason), do: false

  @doc """
  Snapshots the indexer roster and per-indexer back-off state — the raw
  material for `MediaCentaur.Search.IndexerHealth.classify/3`.

  Two reads: `GET /api/v1/indexer` (which indexers exist and are
  enabled) and `GET /api/v1/indexerstatus` (which are temporarily
  disabled after failures, and until when). Prowlarr reports a back-off
  as `disabledTill`; an entry can also carry `disabledTill: null` for a
  failure that didn't escalate — kept, and filtered by the classifier.
  """
  @spec indexer_snapshot(Req.Request.t()) ::
          {:ok, %{indexers: [map()], backoffs: [map()]}} | {:error, term()}
  def indexer_snapshot(client \\ default_client()) do
    with {:ok, indexers} <- get_list(client, "/api/v1/indexer"),
         {:ok, statuses} <- get_list(client, "/api/v1/indexerstatus") do
      {:ok,
       %{
         indexers:
           Enum.map(indexers, fn indexer ->
             %{id: indexer["id"], name: indexer["name"], enabled: indexer["enable"] == true}
           end),
         backoffs:
           Enum.map(statuses, fn status ->
             %{indexer_id: status["indexerId"], disabled_till: parse_datetime(status["disabledTill"])}
           end)
       }}
    end
  end

  defp get_list(client, path) do
    # Health probe — must fail fast like ping/1, never inherit the 60s
    # search budget: an unanswered roster read IS the unhealthy signal.
    case Req.get(client, url: path, receive_timeout: @ping_timeout_ms) do
      {:ok, %{status: 200, body: body}} when is_list(body) ->
        {:ok, body}

      {:ok, %{status: status, body: body}} ->
        Log.warning(:acquisition, "prowlarr #{path} failed — status=#{status}")
        {:error, {:http_error, status, body}}

      {:error, reason} ->
        # Same transient-connectivity treatment as search/2: console-visible,
        # but no `:log` incident — persistent unreachability surfaces through
        # the `:subsystem` track (Search.IncidentContext, ADR-054).
        Log.warning(:acquisition, "prowlarr #{path} error — #{inspect(reason)}", mc_incident: :skip)
        {:error, reason}
    end
  end

  defp parse_datetime(nil), do: nil

  defp parse_datetime(value) when is_binary(value) do
    case DateTime.from_iso8601(value) do
      {:ok, datetime, _offset} -> datetime
      {:error, _reason} -> nil
    end
  end

  @doc """
  Lists download clients configured in Prowlarr.

  Returns a list of `%{id, name, type, protocol, url, username, enabled}`
  maps. The
  `type` is normalized to a lowercase string suitable for the
  `:download_client_type` config key. Passwords are NOT returned —
  Prowlarr deliberately omits them from the API for security.

  Used by the Settings UI's "Detect from Prowlarr" button to pre-fill
  the download client form.
  """
  @spec list_download_clients(Req.Request.t()) :: {:ok, [map()]} | {:error, term()}
  def list_download_clients(client \\ default_client()) do
    case Req.get(client, url: "/api/v1/downloadclient") do
      {:ok, %{status: 200, body: clients}} when is_list(clients) ->
        {:ok, Enum.map(clients, &parse_download_client/1)}

      {:ok, %{status: status, body: body}} ->
        Log.warning(
          :acquisition,
          "prowlarr list_download_clients failed — status=#{status} body=#{inspect(body)}"
        )

        {:error, {:http_error, status, body}}

      {:error, reason} ->
        Log.warning(:acquisition, "prowlarr list_download_clients error — #{inspect(reason)}")
        {:error, reason}
    end
  end

  @doc """
  Prowlarr tests every configured download client from its own side and
  answers per client — the hand-off probe. Reaches the clients from
  inside Prowlarr's network; touches no indexer. ~10 ms.
  """
  @spec test_download_clients(Req.Request.t()) ::
          {:ok, [%{id: integer(), valid?: boolean()}]} | {:error, term()}
  def test_download_clients(client \\ default_client()) do
    case Req.post(client, url: "/api/v1/downloadclient/testall", receive_timeout: @ping_timeout_ms) do
      {:ok, %{status: 200, body: results}} when is_list(results) ->
        {:ok, Enum.map(results, &%{id: &1["id"], valid?: &1["isValid"] == true})}

      {:ok, %{status: status, body: body}} ->
        Log.warning(
          :acquisition,
          "prowlarr downloadclient/testall failed — status=#{status} body=#{inspect(body)}",
          mc_incident: :skip
        )

        {:error, {:http_error, status, body}}

      {:error, reason} ->
        Log.warning(:acquisition, "prowlarr downloadclient/testall error — #{inspect(reason)}",
          mc_incident: :skip
        )

        {:error, reason}
    end
  end

  defp parse_download_client(raw) do
    fields = field_map(raw["fields"])

    host = fields["host"]
    port = fields["port"]
    use_ssl = fields["useSsl"] == true
    scheme = if use_ssl, do: "https", else: "http"

    %{
      id: raw["id"],
      name: raw["name"],
      type: normalize_type(raw["implementation"]),
      protocol: normalize_protocol(raw["protocol"]),
      url: build_url(scheme, host, port),
      username: blank_to_nil(fields["username"]),
      enabled: raw["enable"] == true
    }
  end

  # Prowlarr returns each field as `%{"name" => name, "value" => value, ...}`,
  # but optional fields that are unset come back without the `"value"` key
  # (only "name", "label", "type", etc.). Tolerate the absence.
  defp field_map(fields) when is_list(fields) do
    for %{"name" => name} = field <- fields, into: %{}, do: {name, field["value"]}
  end

  defp field_map(_), do: %{}

  defp build_url(_scheme, nil, _), do: nil
  defp build_url(scheme, host, nil), do: "#{scheme}://#{host}"
  defp build_url(scheme, host, port), do: "#{scheme}://#{host}:#{port}"

  defp normalize_type(nil), do: nil
  defp normalize_type("QBittorrent"), do: "qbittorrent"

  defp normalize_type(implementation) when is_binary(implementation), do: String.downcase(implementation)

  defp normalize_protocol("usenet"), do: :usenet
  defp normalize_protocol("torrent"), do: :torrent
  defp normalize_protocol(_other), do: nil

  defp blank_to_nil(""), do: nil
  defp blank_to_nil(value), do: value

  # Newznab top-level category ids. Callers speak `:movie` / `:tv` — the
  # numbers are this adapter's business, and the parent id covers its
  # children (2045 Movies/UHD, 5070 TV/Anime, …).
  @categories %{movie: 2000, tv: 5000}

  # An id term is a typed search: Prowlarr reads `{ImdbId:…}` only on a
  # movie search. Sent as a plain one it matched nothing and the indexer
  # backed off (measured 2026-12-20).
  defp search_type(query, opts) do
    if Keyword.get(opts, :categories) == :movie and SearchTerms.id_term?(query),
      do: "movie",
      else: "search"
  end

  defp maybe_categories(opts) do
    case Keyword.get(opts, :categories) do
      nil -> []
      kind -> [categories: Map.fetch!(@categories, kind)]
    end
  end
end
