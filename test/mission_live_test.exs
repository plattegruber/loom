defmodule LoomWeb.MissionLiveTest do
  use ExUnit.Case
  import Phoenix.LiveViewTest
  import Phoenix.ConnTest
  @endpoint LoomWeb.Endpoint
  @moduletag :tmp_dir

  setup %{tmp_dir: dir} do
    now = :atomics.new(1, signed: true)

    start_supervised!(
      {Loom.Watch,
       name: Loom.Watch,
       path: Path.join(dir, "quay.json"),
       automatic: false,
       clock: fn -> :atomics.get(now, 1) end}
    )

    %{clock: now}
  end

  test "readiness requires a responsive watch and leaves the world untouched" do
    before = Loom.Watch.read()
    assert response(get(build_conn(), "/healthz"), 200) == "ok"
    assert Loom.Watch.read() == before
    stop_supervised!(Loom.Watch)
    assert response(get(build_conn(), "/healthz"), 503) == "unavailable"
  end

  test "the Director can follow a waiting Skiff without touching simulation state" do
    before = Loom.Watch.read()
    {:ok, view, html} = live(build_conn(), "/")
    assert html =~ "6 / 6 assigned"
    view |> element(".queue a", "Skiff 07") |> render_click()
    assert_patch(view, "/fleet/7")
    assert has_element?(view, ".ship-readings", "Queue position 1")
    assert has_element?(view, ".log", "Requesting 100 kg")
    assert has_element?(view, ".log", "hold outside the lanes")
    refute has_element?(view, ".log", "Skiff 08")
    view |> element(".clear") |> render_click()
    assert has_element?(view, ".log", "Skiff 08")
    assert Loom.Watch.read() == before
  end

  test "pausing one receiver leaves another live and the quay keeps moving", %{clock: clock} do
    {:ok, first, _} = live(build_conn(), "/")
    {:ok, other, _} = live(build_conn(), "/")
    first |> element("button[aria-label='Pause radio']") |> render_click()
    :atomics.put(clock, 1, 11)
    Loom.Watch.tick()
    send(first.pid, :refresh)
    send(other.pid, :refresh)
    assert has_element?(first, ".bays", "Fueling")
    refute has_element?(first, ".log", "Docked at H1")
    assert has_element?(other, ".log", "Docked at H1")
    first |> element("button[aria-label='Resume radio']") |> render_click()
    assert has_element?(first, ".log", "Docked at H1")
    first |> form("#tune", id: "8") |> render_change()
    refute has_element?(first, ".log", "Docked at H1")
  end

  test "the still viewer and forecast are independent of the current world" do
    before = Loom.Watch.read()
    {:ok, view, _} = live(build_conn(), "/")
    view |> element("[aria-label='Hangar deck']") |> render_click()
    assert has_element?(view, "img[src='/art/quay.webp']")
    view |> element("nav a", "Forecast") |> render_click()
    assert_patch(view, "/forecast")
    view |> form("#projection", offset: "180") |> render_change()
    assert has_element?(view, "#projection", "+180s")
    view |> element("button", "Recalculate") |> render_click()
    assert has_element?(view, "#projection", "+0s")
    assert Loom.Watch.read() == before
  end
end
