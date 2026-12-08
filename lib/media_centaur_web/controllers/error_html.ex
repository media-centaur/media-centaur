defmodule MediaCentaurWeb.ErrorHTML do
  @moduledoc """
  The page the endpoint answers an HTML request with when it fails (see
  config/config.exs): the status message, in a document that declares the
  application's name as every page of the install does (the root layout).
  The Android app takes an address for this install by that name, so an
  error on its first load is still read as this install's.
  """
  use MediaCentaurWeb, :html

  def render(template, _assigns) do
    assigns = %{message: Phoenix.Controller.status_message_from_template(template)}

    ~H"""
    <!DOCTYPE html>
    <html lang="en">
      <head>
        <meta charset="utf-8" />
        <meta name="application-name" content="Media Centaur" />
        <.live_title suffix=" · Media Centaur">{@message}</.live_title>
      </head>
      <body>{@message}</body>
    </html>
    """
  end
end
