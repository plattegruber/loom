defmodule LoomWeb.MissionLiveTest do
  use ExUnit.Case
  import Phoenix.LiveViewTest
  import Phoenix.ConnTest
  @endpoint LoomWeb.Endpoint
  @moduletag :tmp_dir

  test "the Director can follow a waiting Skiff without touching simulation state", %{
    tmp_dir: dir
  } do
    start_supervised!(
      {Loom.Watch, name: Loom.Watch, path: Path.join(dir, "quay.json"), automatic: false}
    )

    before = Loom.Watch.read()
    {:ok, view, html} = live(Phoenix.ConnTest.build_conn(), "/")
    assert html =~ "6 / 6 assigned"
    assert has_element?(view, ".queue", "Skiff 07")
    view |> element(".queue button", "Skiff 07") |> render_click()
    assert has_element?(view, ".log", "Requesting 100 kg")
    assert has_element?(view, ".log", "hold outside the lanes")
    refute has_element?(view, ".log", "Skiff 8")
    view |> element(".radio h2 button") |> render_click()
    assert has_element?(view, ".log", "Skiff 8")
    assert Loom.Watch.read() == before
  end
end
