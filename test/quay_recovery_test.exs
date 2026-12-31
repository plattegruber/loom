defmodule Loom.QuayRecoveryTest do
  use ExUnit.Case, async: false
  alias Loom.{Flight, Post, Snapshot, Watch}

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
    w = Loom.Universe.new(100)
    [first | _] = w.skiffs
    {:ok, mail} = Post.settle(w, %{first | activity: %Loom.MailRun{}}, "collected", 100)
    ship = Loom.Skiff.with_fuel(%{hd(mail.skiffs) | activity: first.activity}, Loom.Mass.kg(160))
    Snapshot.save!(path, Loom.Universe.replace(mail, ship))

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
    assert Loom.Mass.to_kg(Watch.read().argosy.delivered) == 0
    assert report(inbound, "docked", 3.96, 0) == "confirmed"

    # The contact is durable even if its reply went missing.
    stop_supervised!(Watch)
    start.(105)
    assert report(inbound, "docked", 3.96, 0) == "hold"
    assert Loom.Mass.to_kg(Watch.read().argosy.delivered) == 10
    stop_supervised!(Watch)
    start.(150)
    w = Watch.read()
    assert Loom.Mass.to_kg(w.argosy.delivered) == 42.125
    assert Loom.Tank.stock_kg(w.argosy.tank) == 47_957.875
    assert Loom.Mass.to_grams(hd(w.skiffs).vehicle.burned) == 2125
    assert Enum.at(w.skiffs, 6).activity.phase == :waiting
    outbound = Flight.visit(hd(w.skiffs))
    assert report(outbound, "lane_clear", 52.0, 2.7) == "hold"
    assert report(outbound, "lane_clear", 55, -0.5) == "hold"
    assert report(outbound, "lane_clear", 55, 2.7, seq: 0) == "hold"
    assert Enum.at(Watch.read().skiffs, 6).activity.phase == :waiting
    assert report(outbound, "lane_clear", 55, 2.7) == "confirmed"
    assert report(outbound, "lane_clear", 55, 2.7) == "hold"
    w = Watch.read()
    assert w.argosy.departures == 1
    assert hd(w.skiffs).cargo.payload == ship.cargo.payload
    assert Loom.Skiff.berth(Enum.at(w.skiffs, 6)) == 1
    assert Enum.at(w.skiffs, 7).activity.phase == :waiting
    assert Loom.Mass.to_kg(w.argosy.delivered) == 42.125
  end
end
