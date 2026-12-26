defmodule MediaCentaurWeb.Components.Acquisition.PursuitActivity do
  @moduledoc """
  Live status card for the pursuit detail page.

  Renders the current_action verb + description, an optional download
  strip per claimed job (`DownloadStrip.download_strip/1`; the modal
  cancels the pursuit, so the strip draws no job cancel), the next_step
  sentence, manual action buttons (driven by `vm.available_actions`), and
  a staleness footnote.
  """

  use Phoenix.Component

  import MediaCentaurWeb.CoreComponents, only: [button: 1, icon: 1, armed_button: 1]

  alias MediaCentaur.Acquisition.ViewModels.PursuitStatus
  alias MediaCentaurWeb.Components.Acquisition.DownloadStrip

  attr :vm, PursuitStatus, required: true
  attr :on_cancel, :string, default: nil
  attr :cancel_armed, :boolean, default: false, doc: "Cancel download is one click from firing."
  attr :on_request_decision, :string, default: nil

  attr :on_search_again, :string,
    default: nil,
    doc:
      "Search again on a given-up pursuit — plans the episodes that did not land, skipping releases already tried."

  attr :on_dismiss, :string,
    default: nil,
    doc:
      "Dismiss on a given-up pursuit the Activity tab still lists — takes it off that list; History keeps it. Nil offers none."

  attr :client_url, :string,
    default: nil,
    doc:
      "The download client's web-UI URL (Downloads.client_web_url/1). Rendered as an \"Open <client>\" link when the current action is an error, so the user can reach the client's own job log."

  def pursuit_activity(assigns) do
    ~H"""
    <section data-nav-zone="pursuit_actions" class="glass-inset rounded-xl p-5 space-y-4">
      <div class="space-y-1">
        <div class={"text-base font-medium #{severity_class(@vm.current_action.severity)}"}>
          {@vm.current_action.verb}
        </div>
        <div class="text-sm text-base-content/80">{@vm.current_action.description}</div>
        <%!-- For search-related verbs ("Searching", "Stopped" after an
              auto-search), surface the literal Prowlarr queries inline
              so "Looking for an acceptable release" is anchored to the
              actual strings being tried. Header carries the canonical
              listing — this is a quick reference next to the verb. --%>
        <ul
          :if={search_related?(@vm.current_action.verb) && @vm.search_queries != []}
          class="text-xs text-base-content/60 space-y-0.5 pt-1"
        >
          <li
            :for={query <- @vm.search_queries}
            class="font-mono text-base-content/70 truncate"
            data-tip={query}
          >
            {query}
          </li>
        </ul>
      </div>

      <div :if={@vm.downloads != []} class="space-y-3">
        <%!-- No queue_item_id: the modal cancels the pursuit, not the job. --%>
        <DownloadStrip.download_strip :for={entry <- @vm.downloads} download={entry.download} bare />
      </div>

      <div :if={@vm.next_step} class="text-xs text-base-content/60">
        Next: {@vm.next_step.description}
      </div>

      <a
        :if={@client_url && @vm.current_action.severity == :error}
        href={@client_url}
        target="_blank"
        rel="noopener"
        class="inline-flex items-center gap-1.5 text-xs text-base-content/60 transition-colors hover:text-base-content"
        data-nav-item
        tabindex="0"
      >
        <.icon name="hero-arrow-top-right-on-square-mini" class="size-3.5" /> Open {client_name(@vm)}
      </a>

      <div :if={@vm.available_actions != []} class="flex flex-wrap gap-2 justify-end pt-1">
        <.button
          :if={:request_decision in @vm.available_actions and @on_request_decision}
          variant="neutral"
          size="sm"
          phx-click={@on_request_decision}
          data-nav-item
          tabindex="0"
        >
          Pick a different release
        </.button>
        <.button
          :if={:search_again in @vm.available_actions and @on_search_again}
          variant="primary"
          size="sm"
          phx-click={@on_search_again}
          data-nav-item
          tabindex="0"
        >
          Search again
        </.button>
        <.button
          :if={@on_dismiss}
          variant="dismiss"
          size="sm"
          phx-click={@on_dismiss}
          data-nav-item
          tabindex="0"
        >
          Dismiss
        </.button>
        <.armed_button
          :if={:cancel in @vm.available_actions and @on_cancel}
          armed={@cancel_armed}
          event={@on_cancel}
          armed_label="Press again to cancel this download"
          variant="dismiss"
        >
          Cancel download
        </.armed_button>
      </div>

      <div :if={staleness_message(@vm)} class={"text-xs #{staleness_class(@vm.staleness)}"}>
        {staleness_message(@vm)}
      </div>
    </section>
    """
  end

  defp client_name(%PursuitStatus{download: %{client: client}}) when is_binary(client), do: client
  defp client_name(_vm), do: "download client"

  defp severity_class(:success), do: "text-success"
  defp severity_class(:warning), do: "text-warning"
  defp severity_class(:error), do: "text-error"
  defp severity_class(_), do: "text-base-content"

  # Verbs the PursuitStatus VM uses for search-flavored states. Kept as a
  # small allow-list to avoid the query list trailing every verb.
  defp search_related?(verb) when verb in ["Searching", "Seeking", "Stopped"], do: true
  defp search_related?(_), do: false

  defp staleness_class(:very_stale), do: "text-error"
  defp staleness_class(:stale), do: "text-warning"
  defp staleness_class(_), do: "text-base-content/55"

  defp staleness_message(%{staleness: :fresh}), do: nil
  defp staleness_message(%{last_activity_at: nil}), do: nil

  defp staleness_message(%{last_activity_at: ts}) do
    "Last activity: #{relative_time(ts)}"
  end

  defp relative_time(%DateTime{} = ts) do
    diff_seconds = DateTime.diff(DateTime.utc_now(:second), ts)

    cond do
      diff_seconds < 60 -> "#{diff_seconds}s ago"
      diff_seconds < 3600 -> "#{div(diff_seconds, 60)}m ago"
      diff_seconds < 86_400 -> "#{div(diff_seconds, 3600)}h ago"
      true -> "#{div(diff_seconds, 86_400)}d ago"
    end
  end
end
