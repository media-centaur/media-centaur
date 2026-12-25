defmodule MediaCentaur.Acquisition.Pursuits.Events.AutoCancelled do
  @moduledoc "Recorded once per release that failed (`Commands.FailTarget`), however many units it covered."

  # `target_id` names the release abandoned (nil on rows from before it
  # was recorded). `detail` is the download client's own failure message (SABnzbd's
  # `fail_message`) when the reason is a client-reported terminal
  # failure; nil for the other auto-cancel reasons.
  use MediaCentaur.Acquisition.Pursuits.Events.Define,
    kind: "auto_cancelled",
    payload_keys: [:reason, :detail, :target_id]
end
