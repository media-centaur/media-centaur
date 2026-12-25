defmodule MediaCentaur.Downloads.WiringStackAgreementTest do
  @moduledoc """
  The file `prowlarr-stack` writes is a file `Wiring` reads. The stack keeps a
  sample, which its own tests hold equal to what its setup writes. That sample
  goes through `Wiring.read/1` and `Wiring.proposal/0`, so a field renamed on
  either side fails here before a release carries it.

  The stack's checkout is `PROWLARR_STACK_DIR`, or the sibling directory
  `../prowlarr-stack`. CI checks it out at its `main`.
  """

  use MediaCentaur.DataCase, async: false

  alias MediaCentaur.Downloads.Wiring
  alias MediaCentaur.Secret

  @moduletag :tmp_dir

  setup %{tmp_dir: tmp_dir} do
    stack_dir = System.get_env("PROWLARR_STACK_DIR") || Path.expand("../prowlarr-stack")
    sample = Path.join(stack_dir, "internal/stack/testdata/wiring.json")

    if !File.exists?(sample) do
      flunk("""
      No sample wiring file at #{sample}. Clone
      https://github.com/media-centaur/prowlarr-stack beside this repository,
      or set PROWLARR_STACK_DIR to a checkout.
      """)
    end

    # A checkout's file may be writable by the group, which `Wiring` refuses.
    path = Path.join(tmp_dir, "wiring.json")
    File.cp!(sample, path)
    File.chmod!(path, 0o600)
    Application.put_env(:media_centaur, :stack_wiring_path, path)
    %{path: path}
  end

  test "the stack's file reads as a wiring with every connection", %{path: path} do
    assert {:ok, %Wiring{} = wiring} = Wiring.read(path)

    assert wiring.stack_version == "v9.9.9"
    assert wiring.prowlarr.url == "http://127.0.0.1:9696"
    assert Secret.expose(wiring.prowlarr.api_key) == "sample-search-key"

    assert %{type: "qbittorrent", url: "http://127.0.0.1:8082", username: "admin"} = wiring.torrent
    assert Secret.expose(wiring.torrent.password) == ~S(sample "quoted" \ password)

    assert %{type: "sabnzbd", url: "http://127.0.0.1:8085"} = wiring.usenet
    assert Secret.expose(wiring.usenet.api_key) == "sample-usenet-key"

    assert wiring.completed_dir == "/mnt/videos/completed"
  end

  test "the stack's file is proposed and accepted whole", %{path: _path} do
    assert {:proposal, proposal} = Wiring.proposal()

    assert [:prowlarr, :download_client, :usenet_download_client] =
             Enum.map(proposal.connections, & &1.id)

    assert {:ok, [:prowlarr, :download_client, :usenet_download_client]} =
             Wiring.accept(proposal.digest, &MediaCentaur.Capabilities.save_integration/2)

    assert Wiring.proposal() == :none
  end
end
