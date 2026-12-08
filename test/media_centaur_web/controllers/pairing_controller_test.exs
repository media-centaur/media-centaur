defmodule MediaCentaurWeb.PairingControllerTest do
  use MediaCentaurWeb.ConnCase, async: false

  alias MediaCentaur.Players

  @lan {192, 168, 1, 20}

  defp from_lan(conn), do: %{conn | remote_ip: @lan}

  test "the host has nothing to pair and is sent home", %{conn: conn} do
    assert redirected_to(get(conn, ~p"/pair")) == "/"
  end

  test "while remote players is off, a LAN device sees the feature's off state and cannot pair", %{
    conn: conn
  } do
    %{code: code} = Players.start_pairing()
    MediaCentaur.Features.set(:players, false)
    # The runtime stops the pairing process on the broadcast; settle it.
    MediaCentaur.Features.Runtime.reconcile()

    html = conn |> from_lan() |> get(~p"/pair") |> html_response(200)
    assert html =~ "Remote players is off"
    assert html =~ "Settings → Feature Flags"
    refute html =~ ~s|name="pairing[code]"|

    html =
      conn
      |> from_lan()
      |> post(~p"/pair", %{"pairing" => %{"name" => "Living room TV", "code" => code}})
      |> html_response(200)

    assert html =~ "Remote players is off"
    assert Players.list() == []
  end

  # The Android app takes an address for this install by this tag
  # (`PageLoad` in the app); the pairing page is the first one it loads.
  test "the pairing page declares the application's name", %{conn: conn} do
    assert conn
           |> from_lan()
           |> get(~p"/pair")
           |> html_response(200)
           |> LazyHTML.from_document()
           |> LazyHTML.query(~s|meta[name="application-name"]|)
           |> LazyHTML.attribute("content") == ["Media Centaur"]
  end

  test "a LAN device sees the pairing form", %{conn: conn} do
    html = conn |> from_lan() |> get(~p"/pair") |> html_response(200)
    assert html =~ "Pair this device"
    assert html =~ "Settings → Players"
  end

  # The kit's `.input` takes a caller's class in place of its own, so a
  # class added for the code's look must carry the field's styling too:
  # without it the field drew no box at all (seen on the TV, 2026-10-23).
  test "both fields are drawn as the kit's inputs", %{conn: conn} do
    html = conn |> from_lan() |> get(~p"/pair") |> html_response(200)

    for name <- ["pairing[name]", "pairing[code]"] do
      [class] =
        html
        |> LazyHTML.from_document()
        |> LazyHTML.query(~s|input[name="#{name}"]|)
        |> LazyHTML.attribute("class")

      assert "input" in String.split(class), "#{name} is not drawn as an input: #{inspect(class)}"
    end
  end

  test "the open code with a name pairs the device: the session holds the player, home follows",
       %{conn: conn} do
    %{code: code} = Players.start_pairing()

    conn =
      conn
      |> from_lan()
      |> post(~p"/pair", %{"pairing" => %{"name" => "Living room TV", "code" => code}})

    assert redirected_to(conn) == "/"
    [player] = Players.list()
    assert player.name == "Living room TV"
    assert get_session(conn, "player_id") == player.id
  end

  test "a wrong code re-renders the form with the reason and keeps the name", %{conn: conn} do
    %{code: code} = Players.start_pairing()
    wrong = if code == "000000", do: "000001", else: "000000"

    conn =
      conn
      |> from_lan()
      |> post(~p"/pair", %{"pairing" => %{"name" => "Living room TV", "code" => wrong}})

    html = html_response(conn, 200)
    assert html =~ "code"
    assert html =~ "Living room TV"
    assert get_session(conn, "player_id") == nil
    assert Players.list() == []
  end

  test "a missing name re-renders the form and leaves the code open", %{conn: conn} do
    %{code: code} = Players.start_pairing()

    conn = conn |> from_lan() |> post(~p"/pair", %{"pairing" => %{"name" => "  ", "code" => code}})

    assert html_response(conn, 200) =~ "name"
    assert Players.pairing() != nil
  end
end
