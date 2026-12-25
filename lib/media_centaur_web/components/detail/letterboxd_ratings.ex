defmodule MediaCentaurWeb.Components.Detail.LetterboxdRatings do
  @moduledoc """
  A film's ratings from Letterboxd, beside its synopsis on the title
  detail: Letterboxd's own embed (the histogram, the weighted average and
  their logo), as one control that opens the film's page there.

  The embed is an `<iframe>` the viewing device loads from Letterboxd, so
  a device contacts them each time a film's detail opens; the
  `:letterboxd` feature (ADR-081) is what draws it, and off nothing is
  requested. Letterboxd covers films only and finds one by its TMDB id.

  ## The embed

  Documented at <https://letterboxd.com/about/embed-our-ratings/>. Three
  things there bind this component: the title may be hidden only where
  the page shows it unambiguously (the modal's lockup does), their
  background only over a solid colour, and the frame's height must never
  crop their logo. The guide spells the options `noTitle` and
  `noBackground`; their server honours only the lowercase spellings
  (checked 2026-12-25).

  The box's border, background and padding are drawn here, in their dark
  theme's colours, not by the frame. At a fractional UI scale the browser
  rounds the frame's height down and drops its last row of pixels, which
  was their bottom border.

  A film nobody has rated draws their logo alone, and one they do not
  have draws their not-found page: a frame from another site cannot be
  read, so neither can be told apart here.

  ## The control

  The link lies over the frame and the frame takes no pointer and no
  focus: inside it, focus would leave the page and the input system with
  it. The frame's id carries the film, so another film in the open modal
  is a new frame; changing the address of an existing one would add an
  entry to the browser's history.
  """

  use MediaCentaurWeb, :html

  attr :tmdb_id, :integer, required: true, doc: "the film's TMDB id."
  attr :class, :string, default: nil

  def letterboxd_ratings(assigns) do
    ~H"""
    <div
      data-component="letterboxd-ratings"
      data-nav-zone="detail_letterboxd"
      class={[
        "relative h-[110px] w-60 shrink-0 border border-[#456] bg-[#14181c] px-4 py-2",
        @class
      ]}
    >
      <iframe
        id={"letterboxd-ratings-#{@tmdb_id}"}
        src={"https://embed.letterboxd.com/tmdb/#{@tmdb_id}/embed-histogram/?notitle=true&nobackground=true&theme=dark"}
        class="pointer-events-none block size-full border-0 [color-scheme:normal]"
        scrolling="no"
        tabindex="-1"
        aria-hidden="true"
        referrerpolicy="no-referrer"
      ></iframe>
      <a
        href={"https://letterboxd.com/tmdb/#{@tmdb_id}"}
        target="_blank"
        rel="noopener noreferrer"
        class="absolute inset-0"
        data-nav-item
        tabindex="0"
        data-tip="Open on Letterboxd"
        aria-label="Ratings on Letterboxd"
      ></a>
    </div>
    """
  end
end
