defmodule Loom.QuayRecoveryTest do
  use ExUnit.Case, async: false
  alias Loom.{Argosy, Flight, Post, Snapshot, Watch}

  @moduletag :tmp_dir
  @key "skiff-01"

  defp report(tag, event, x, vx, opts \\ []) do
    motion = %{
      "p" => [x, -3.38, -0.16],
      "v" => [vx, 0, 0],
      "q" => [0, 0, 1, 0],
      "at" => 100_000
    }

    hull = %{"motion" => motion, "fields" => %{"meter" => 2.125}}
    d = %{entities: %{@key => hull}, grants: %{@key => %{seq: Keyword.get(opts, :seq, 1)}}}

    msg = %{
      "entity_id" => @key,
      "name" => event,
      "at" => Keyword.get(opts, :at, 100_000),
      "args" => %{"visit" => tag}
    }

    {^d, result} = Flight.report(d, msg, Keyword.get(opts, :mode, :live))
    result
  end

  test "a loaded inbound ship must prove contact and exit again after a lost grant", %{
    tmp_dir: dir
  } do
    path = Path.join(dir, "recovery.json")
    w = Argosy.new(100)
    [first | _] = w.skiffs
    {:ok, mail} = Post.settle(w, %{first | phase: :on_route}, "collected", 100)
    ship = %{hd(mail.skiffs) | phase: :approaching, fuel_kg: 160}
    Snapshot.save!(path, Argosy.replace(mail, ship))

    start = fn t ->
      start_supervised!(
        {Watch, name: Watch, path: path, physical: true, automatic: false, clock: fn -> t end}
      )
    end

    start.(100)
    inbound = Flight.visit(ship)
    assert report(inbound, "docked", 6.40, -2.65) == "hold"
    assert report(inbound, "docked", 3.96, -0.2) == "hold"
    assert report(inbound, "docked", 3.96, 0, seq: 0) == "hold"
    assert report(inbound, "docked", 3.96, 0, at: 99_200) == "hold"
    assert report(inbound, "docked", 3.96, 0, mode: :reconcile) == "hold"
    assert Watch.read().delivered_kg == 0
    assert report(inbound, "docked", 3.96, 0) == "confirmed"

    # The contact is durable even if its reply went missing.
    stop_supervised!(Watch)
    start.(105)
    assert report(inbound, "docked", 3.96, 0) == "hold"
    assert Watch.read().delivered_kg == 10
    stop_supervised!(Watch)
    start.(150)
    w = Watch.read()
    assert w.delivered_kg == 42.125
    assert w.tank.fuel_kg == 47_957.875
    assert hd(w.skiffs).burned_g == 2125
    assert Enum.at(w.skiffs, 6).phase == :waiting
    outbound = Flight.visit(hd(w.skiffs))
    assert report(outbound, "lane_clear", 52.0, 2.7) == "hold"
    assert report(outbound, "lane_clear", 55, -0.5) == "hold"
    assert report(outbound, "lane_clear", 55, 2.7, seq: 0) == "hold"
    assert Enum.at(Watch.read().skiffs, 6).phase == :waiting
    assert report(outbound, "lane_clear", 55, 2.7) == "confirmed"
    assert report(outbound, "lane_clear", 55, 2.7) == "hold"
    w = Watch.read()
    assert w.departures == 1
    assert hd(w.skiffs).payload == ship.payload
    assert Enum.at(w.skiffs, 6).hangar_id == 1
    assert Enum.at(w.skiffs, 7).phase == :waiting
    assert w.delivered_kg == 42.125
  end
end
