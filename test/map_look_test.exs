defmodule LoomWeb.MapLookTest do
  use ExUnit.Case, async: true
  import Phoenix.LiveViewTest, only: [render_component: 2]
  alias Loom.{Chart, Flight, Universe}

  @motion %{"p" => [-56.0, 343, 26.0], "v" => [-1.5, 2.0, 0.0], "q" => [0, 0, 1, 0]}

  test "a tracked ship shows its place and speed" do
    html = panel(%{"motion" => @motion}, :physics)
    assert html =~ ~r/data-state="active">Tracking · 1 Hz/
    assert reading(html, "at-X") =~ ~s(value="-56.0")
    assert reading(html, "at-Y") =~ ~s(value="343.0")
    assert reading(html, "speed") =~ ~s(value="2.5")
  end

  test "a ship that lost its flight keeps its last place but claims no speed" do
    html = panel(%{"motion" => @motion}, :host)
    assert html =~ "Last known position"
    assert reading(html, "at-X") =~ ~s(value="-56.0")
    refute html =~ ~s(id="speed")
  end

  test "a ship never heard from shows no place" do
    html = panel(%{}, :host)
    assert html =~ "Awaiting telemetry"
    refute html =~ "at-X"
  end

  defp panel(entity, owner) do
    w = Universe.new(100)
    ship = hd(w.skiffs)
    key = Flight.id(ship.id)

    render_component(&LoomWeb.Instruments.chart/1,
      survey: Chart.snapshot(w, %{entities: %{key => entity}, owners: %{key => owner}}),
      trail: [],
      now: 100,
      desk: w,
      ship: ship
    )
  end

  defp reading(html, id), do: hd(Regex.run(~r/<loom-readout[^>]*id="#{id}"[^>]*>/, html))
end
