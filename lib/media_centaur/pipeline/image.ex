defmodule MediaCentaur.Pipeline.Image do
  @moduledoc """
  Broadway pipeline that downloads and resizes images asynchronously.

  Listens for `{:images_pending, %{entity_id, media_dir}}` events on the
  `"pipeline:images"` PubSub topic, queries pending queue entries,
  downloads from TMDB CDN, resizes to spec, writes to disk, and — in one
  transaction — marks queue entries complete and records each image
  (`Library.Images.ready/1`).

  Broadway config: 1 producer (PubSub subscriber), 8 processors (image
  work is I/O-bound — TMDB CDN fetch + libvips resize + disk write — so
  concurrency well above core count helps without a CPU spike), 1 batcher
  (collects entity IDs for broadcast).
  """
  use Broadway
  require MediaCentaur.Log, as: Log

  alias MediaCentaur.ImageFiles
  alias MediaCentaur.Library

  alias MediaCentaur.Library.ImageCache
  alias MediaCentaur.Pipeline.{ImageQueue, ImageProcessor}
  alias MediaCentaur.Repo

  @processor_concurrency 8

  @doc "Processor slots this pipeline runs — the Status page's slot count."
  def processor_concurrency, do: @processor_concurrency

  def start_link(_opts) do
    Broadway.start_link(__MODULE__,
      name: __MODULE__,
      producer: [
        module: {MediaCentaur.Pipeline.Image.Producer, []},
        concurrency: 1
      ],
      processors: [default: [concurrency: @processor_concurrency]],
      batchers: [default: [concurrency: 1, batch_size: 20, batch_timeout: 5_000]]
    )
  end

  @impl true
  def handle_message(:default, message, _context) do
    %{queue_entry: entry, owner_id: owner_id, entity_id: entity_id, media_dir: media_dir} =
      message.data

    extension = ImageProcessor.output_extension(entry.role)
    relative_path = "#{owner_id}/#{entry.role}.#{extension}"
    images_dir = ImageCache.dir_for(media_dir)
    dest_path = Path.join(images_dir, relative_path)

    telemetry_metadata = %{role: entry.role, entity_id: entity_id}
    start_time = System.monotonic_time()

    :telemetry.execute(
      [:media_centaur, :image_pipeline, :download, :start],
      %{system_time: System.system_time()},
      telemetry_metadata
    )

    case ImageProcessor.download_and_resize(entry.source_url, entry.role, dest_path) do
      :ok ->
        duration = System.monotonic_time() - start_time
        Log.info(:pipeline, "downloaded image — #{relative_path}")

        :telemetry.execute(
          [:media_centaur, :image_pipeline, :download, :stop],
          %{duration: duration},
          Map.put(telemetry_metadata, :result, :ok)
        )

        Broadway.Message.update_data(message, fn data ->
          Map.merge(data, %{relative_path: relative_path, extension: extension})
        end)

      {:error, category, reason} ->
        duration = System.monotonic_time() - start_time

        Log.warning(
          :pipeline,
          "image download failed (#{category}) #{entry.role} for #{owner_id}: #{inspect(reason)}",
          ImageFiles.incident_metadata(reason)
        )

        :telemetry.execute(
          [:media_centaur, :image_pipeline, :download, :stop],
          %{duration: duration},
          Map.merge(telemetry_metadata, %{result: :error, error_reason: inspect(reason)})
        )

        Broadway.Message.failed(message, {category, reason})
    end
  end

  @impl true
  def handle_batch(:default, messages, _batch_info, _context) do
    entries = Enum.map(messages, & &1.data.queue_entry)

    # The entries turn complete and their images are recorded together: a
    # finished download always has its `Library.Image` row.
    {:ok, :ok} =
      Repo.transaction(fn ->
        ImageQueue.update_statuses(entries, :complete)
        Enum.each(messages, &record_image/1)
      end)

    entity_ids =
      messages
      |> MapSet.new(fn message -> message.data.entity_id end)
      |> MapSet.delete(nil)
      |> MapSet.to_list()

    if entity_ids != [] do
      Log.info(
        :pipeline,
        "image batch complete, broadcasting #{length(entity_ids)} entity changes"
      )

      Library.broadcast_entities_changed(entity_ids)
    end

    messages
  end

  defp record_image(%Broadway.Message{data: data}) do
    %{queue_entry: entry, relative_path: relative_path, extension: extension, owner_id: owner_id} = data

    Library.Images.ready(%{
      owner_id: owner_id,
      owner_type: entry.owner_type,
      role: entry.role,
      content_url: relative_path,
      extension: extension
    })
  end

  @impl true
  def handle_failed(messages, _context) do
    {permanent, transient} =
      messages
      |> Enum.filter(&match?(%{status: {:failed, _}}, &1))
      |> Enum.split_with(fn %{status: {:failed, {category, _}}} -> category == :permanent end)

    Enum.each(permanent ++ transient, fn
      %{status: {:failed, {category, reason}}, data: %{owner_id: owner_id, queue_entry: entry}} ->
        Log.warning(
          :pipeline,
          "image failed (#{category}): #{entry.role} for #{owner_id} — #{inspect(reason)}"
        )
    end)

    permanent_entries = Enum.map(permanent, & &1.data.queue_entry)
    transient_entries = Enum.map(transient, & &1.data.queue_entry)

    ImageQueue.update_statuses(permanent_entries, :permanent)
    ImageQueue.mark_failed_batch(transient_entries)

    messages
  end
end
