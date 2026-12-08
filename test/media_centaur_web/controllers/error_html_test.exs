defmodule MediaCentaurWeb.ErrorHTMLTest do
  use MediaCentaurWeb.ConnCase, async: true

  # Bring render_to_string/4 for testing custom views
  import Phoenix.Template, only: [render_to_string: 4]

  test "renders 404.html" do
    assert render_to_string(MediaCentaurWeb.ErrorHTML, "404", "html", []) =~ "Not Found"
  end

  test "renders 500.html" do
    assert render_to_string(MediaCentaurWeb.ErrorHTML, "500", "html", []) =~
             "Internal Server Error"
  end

  # The Android app takes an address for this install by the application
  # name its first page declares; an error page is still the install's.
  test "an error page declares the application's name" do
    assert MediaCentaurWeb.ErrorHTML
           |> render_to_string("500", "html", [])
           |> LazyHTML.from_document()
           |> LazyHTML.query(~s|meta[name="application-name"]|)
           |> LazyHTML.attribute("content") == ["Media Centaur"]
  end
end
