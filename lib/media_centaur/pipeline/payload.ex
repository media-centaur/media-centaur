defmodule MediaCentaur.Pipeline.Payload do
  @moduledoc """
  Carries all intermediate state through the pipeline stages.

  Each stage reads from and writes to this struct. The pipeline chains
  stages with `with`, and each stage returns `{:ok, payload}`,
  `{:needs_review, payload}`, or `{:error, reason}`.

  ## Fields by stage

  **Input (set by producer):**
  - `file_path` — absolute path to the video file
  - `media_directory` — the media directory it was detected in

  **Parse stage:**
  - `parsed` — `%Parser.Result{}` with title, year, type, season, episode
  - `duration_seconds` — the file's playing time. Discovery probes the
    file after parsing it; Import reads what that probe stored. nil when
    the file could not be probed

  **Search stage:**
  - `tmdb_id` — integer TMDB ID of the best match
  - `tmdb_type` — `:movie` or `:tv`
  - `confidence` — float confidence score
  - `match_title` — title of the matched TMDB result
  - `match_year` — year of the matched TMDB result
  - `match_poster_path` — poster path from TMDB
  - `candidates` — list of all scored candidates (for review)
  - `wanted_title` — the title a grab of ours asked for, set when the
    match contradicts it (the review row's reason)
  - `length_mismatch` — `%{duration_seconds, runtime_seconds}`, set when
    the file is far from the matched film's length (the review row's
    reason)

  **Discovery outcome (set by `Discovery.process/1`):**
  - `discovery_status` — `:matched` or `:needs_review`. The Discovery
    batcher broadcasts only `:matched` payloads for import; a
    `:needs_review` payload still carries `tmdb_id`/`confidence` (the
    review UI shows the best candidate), so field presence cannot
    distinguish the two outcomes.

  **FetchMetadata stage:**
  - `metadata` — structured map with entity attrs, images, identifiers

  **Ingest stage:**
  - `entity_id` — UUID of the created/found entity
  - `ingest_status` — `:new`, `:new_child`, or `:existing`
  - `pending_images` — list of image maps to queue for download
  """

  @type t :: %__MODULE__{}

  defstruct [
    # Input
    :file_path,
    :media_directory,

    # Parse stage
    :parsed,
    :duration_seconds,

    # Search stage
    :tmdb_id,
    :tmdb_type,
    :confidence,
    :match_title,
    :match_year,
    :match_poster_path,
    :candidates,
    :wanted_title,
    :length_mismatch,

    # Discovery outcome
    :discovery_status,

    # FetchMetadata stage
    :metadata,

    # Ingest stage
    :entity_id,
    :ingest_status,
    :pending_images
  ]
end
