defmodule LoomWeb.FleetLookTest do
  use ExUnit.Case, async: true
  import Phoenix.LiveViewTest, only: [render_component: 2]
  alias Loom.{Flight, MailRun, Mass, Post, Propellant, Skiff, Universe}

  test "the drain is offered only to a linked ship on route with fuel to lose" do
    w = on_route(200)
    assert hold(panel(w, 15)) =~ ~s(phx-click="test_low")
    refute hold(panel(w, 15)) =~ "disabled"
    assert hold(panel(w, 0)) =~ "disabled"
    assert hold(panel(on_route(5), 15)) =~ "disabled"
    assert hold(panel(called(), 15)) =~ "disabled"
  end

  test "the tank warns once the pilot has reached the reserve" do
    refute level(panel(on_route(91), 15)) =~ " low="
    assert level(panel(on_route(90), 15)) =~ ~s( low="90")
  end

  test "a waiting pilot's radio call outranks its place in the queue" do
    html = panel(called(), 15)
    assert html =~ "Calling Argosy"
    refute html =~ "Queue position"
  end

  test "without a flight system the page claims no order, tank rail or next stop" do
    html = panel(on_route(200), nil)
    refute html =~ "Delivery order"
    refute html =~ "<loom-level"
    assert html =~ "On route"
    assert html =~ "—"
  end

  test "the route marks the stop the Skiff must reach next" do
    w = on_route(200)
    assert panel(w, 15) =~ ~r/aria-current="step">A · Pickup/
    {:ok, loaded} = Flight.settle(w, Flight.visit(hd(w.skiffs)), "collected", 101)
    assert panel(loaded, 15) =~ ~r/aria-current="step">B · Delivery/
  end

  defp on_route(kg) do
    w = Universe.new(100)
    ship = Skiff.with_fuel(%{hd(w.skiffs) | activity: %MailRun{}}, Mass.kg(kg))
    %{w | skiffs: [ship], post_a: Map.take(w.post_a, [Post.label(ship)])}
  end

  defp called, do: Propellant.meter(on_route(200), %{1 => 110_000}, 102)

  defp panel(w, flight) do
    render_component(&LoomWeb.Instruments.fleet/1,
      flight: flight,
      modelled: false,
      finished: false,
      skiffs: w.skiffs,
      desk: w,
      channel: nil,
      ship: hd(w.skiffs),
      now: 102,
      queue: w.skiffs,
      hold: "Awaiting assignment"
    )
  end

  defp hold(html), do: hd(Regex.run(~r/<loom-hold[^>]*>/, html))
  defp level(html), do: hd(Regex.run(~r/<loom-level[^>]*>/, html))
end
