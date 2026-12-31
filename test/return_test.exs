defmodule Loom.ReturnTest do
  use ExUnit.Case, async: true
  alias Loom.{Flight, Return}

  defp watch(row) do
    %{
      entities: %{"dredger-07" => row},
      owners: %{"dredger-07" => :physics},
      grants: %{"dredger-07" => %{seq: 7}}
    }
  end

  @msg %{
    "entity_id" => "dredger-07",
    "name" => "on_station",
    "args" => %{"visit" => "D07-0001"},
    "at" => 10_000
  }

  test "one resident hull out of twenty thousand, a physical load and a bounded draw" do
    for bp <- 1000..2000 do
      t = Return.initial(10_000, bp, "SplitKeel") |> watch() |> Return.survey()
      assert t.fleet == %{total: 20_000, away: 19_999, local: 1}
      assert t.initial in 5000..10000
      assert t.mass == 50_000 + t.initial + 146_631.491
      assert t.distance == 61_200.0
      assert t.ice.id == "ICE-0001"
    end
  end

  test "an outage freezes the six-axis state with its meter and catch" do
    a = Return.initial(10_000, 1234) |> put_in(["fields", "meter"], 34.75)
    b = Flight.advance(a, 20_000, :offline)
    assert b == put_in(a, ["motion", "at"], 20_000)
    s = watch(b)
    t = Return.survey(%{s | owners: %{}})
    assert t.status == "Flight held"
    assert t.fuel == 6135.25
    assert t.mass == 50_000 + 6135.25 + t.ice.mass_kg
  end

  test "only the current lease can close the approach and the load stays aboard" do
    tug = Return.initial(10_000, 1610, "SplitKeel")

    stationary =
      tug |> put_in(["motion", "p"], [-91, 1050, 55]) |> put_in(["motion", "v"], [0, 0, 0])

    d = watch(stationary)
    assert {^d, "hold"} = Flight.report(d, @msg, :reconcile)

    for bad <- [
          tug,
          put_in(stationary, ["motion", "w"], [0, 0, 0.4]),
          put_in(stationary, ["motion", "v"], [0, 0.2, 0]),
          put_in(stationary, ["motion", "q"], [0, 0, 0, 1]),
          put_in(stationary, ["motion", "p"], [-91, 900, 55])
        ] do
      w = watch(bad)
      assert {^w, "hold"} = Flight.report(w, @msg, :live)
    end

    assert {^d, "hold"} = Flight.report(d, %{@msg | "at" => 7500}, :live)
    assert {^d, "hold"} = Flight.report(d, put_in(@msg, ["args", "visit"], "stale"), :live)
    assert {:patch, %{"dispatch" => order}, "confirmed"} = Flight.report(d, @msg, :live)
    assert order == "D07-0001/SplitKeel/ICE-0001/8050/Stern/1050/holding"
    next = put_in(d, [:entities, "dredger-07", "fields", "dispatch"], order)
    assert {^next, "hold"} = Flight.report(next, @msg, :live)
    assert Return.survey(next).ice == Return.survey(d).ice
  end

  @tag :tmp_dir
  test "stern is exclusive across a reboot and independent of fuel berths", %{tmp_dir: dir} do
    opts = [
      path: Path.join(dir, "watch.json"),
      automatic: false,
      physical: true,
      clock: fn -> 1000 end
    ]

    {:ok, w} = Loom.Watch.start_link(opts)
    before = Loom.Watch.read(w)
    assert {:ok, 1542} = GenServer.call(w, {:reserve_stern, "D07-0001", 1542})
    assert :occupied = GenServer.call(w, {:reserve_stern, "D08-0002", 1700})
    GenServer.stop(w)
    {:ok, w} = Loom.Watch.start_link(opts)
    assert {:ok, 1542} = GenServer.call(w, {:reserve_stern, "D07-0001", 1299})
    for _ <- 1..2, do: assert(:ok == GenServer.call(w, {:stern_stop, "D07-0001"}))
    after_stop = Loom.Watch.read(w)
    assert after_stop.argosy.stern["closed"] and after_stop.argosy.stern["stopped"]
    assert after_stop.argosy.tank == before.argosy.tank
    assert after_stop.skiffs == before.skiffs
    assert Enum.count(after_stop.radio, &String.starts_with?(&1.text, "Holding outside")) == 1
    GenServer.stop(w)
  end

  defp at_phase(phase, y, vy, fragment) do
    Return.initial(10000, 1000, "BlueShelf")
    |> update_in(["fields", "dispatch"], &String.replace(&1, "approach", phase))
    |> put_in(["fields", "fragment"], fragment)
    |> put_in(["motion", "p"], [-91, y, 55])
    |> put_in(["motion", "v"], [0, vy, 0])
    |> watch()
  end

  defp coast(y), do: "-91.050,#{y},55.0,0,-1.65,0,0,0,1,0,0,0,0"

  test "release drops only the ice mass. A partial crossing cannot settle raw inventory" do
    locked = at_phase("cleared", 328, -1.65, "gripped")
    free = at_phase("cleared", 333, -1.25, coast(319))
    assert Return.survey(locked).mass == 55000 + 87579.481
    assert Return.survey(free).mass == 55000

    assert {:patch, %{"dispatch" => order}, "confirmed"} =
             Flight.report(free, %{@msg | "name" => "released"}, :live)

    assert String.ends_with?(order, "/drifting")

    for bad <- [
          at_phase("drifting", 322, 0, coast(263)),
          at_phase("drifting", 322, 0, coast(253)),
          at_phase("drifting", 322, 0, "gripped"),
          at_phase("drifting", 322, 0, String.replace(coast(205), "-91.050", "-89.0")),
          at_phase("drifting", 322, -0.2, coast(205))
        ] do
      assert {^bad, "hold"} = Flight.report(bad, %{@msg | "name" => "through"}, :live)
    end
  end

  @tag :tmp_dir
  test "loss of acceptance reply and restart leave one raw lot, no fuel and a reserved lane until clear",
       %{tmp_dir: dir} do
    opts = [
      path: Path.join(dir, "raw.json"),
      automatic: false,
      physical: true,
      clock: fn -> 1000 end
    ]

    {:ok, w} = Loom.Watch.start_link(opts)
    assert {:ok, 1000} = GenServer.call(w, {:reserve_stern, "D07-0001", 1000})
    before = Loom.Watch.read(w)
    d = at_phase("drifting", 322, 0, coast(205))
    msg = %{@msg | "name" => "through"}
    assert {:patch, %{"dispatch" => order}, "confirmed"} = Flight.report(d, msg, :live)
    stored = put_in(d, [:entities, "dredger-07", "fields", "dispatch"], order)
    assert {^stored, "hold"} = Flight.report(stored, msg, :live)
    item = Return.survey(stored).ice
    :ok = GenServer.call(w, {:stern_stage, "D07-0001", "accepted", item})
    GenServer.stop(w)
    {:ok, w} = Loom.Watch.start_link(opts)
    :ok = GenServer.call(w, {:stern_stage, "D07-0001", "accepted", item})
    assert Loom.Watch.read(w).argosy.stern["reserved"]
    assert {^stored, "hold"} = Flight.report(stored, %{@msg | "name" => "clear"}, :live)
    off = put_in(stored, [:entities, "dredger-07", "motion", "p"], [-1, 340, 55])
    assert {:patch, _, _} = Flight.report(off, %{@msg | "name" => "clear"}, :live)
    :ok = GenServer.call(w, {:stern_stage, "D07-0001", "clear", item})
    last = Loom.Watch.read(w)
    assert last.argosy.tank == before.argosy.tank
    refute last.argosy.stern["reserved"]
    assert map_size(last.argosy.raw_ice) == 1
    assert last.argosy.raw_ice["ICE-0001"]["mass_kg"] == 87579.481
    assert last.argosy.raw_ice["ICE-0001"]["accepted_at"] == 10000
    assert Enum.count(last.radio, &String.contains?(&1.text, "Raw ice only")) == 1
    GenServer.stop(w)
  end

  test "only a settled, aligned approach can open the stern and authorize release" do
    d = at_phase("holding", 1050, 0, "gripped")

    assert {:patch, %{"dispatch" => inbound}, _} =
             Flight.report(d, %{@msg | "name" => "lane_open"}, :live)

    assert String.ends_with?(inbound, "/inbound")
    final = at_phase("inbound", 415, -1.65, "gripped")
    msg = %{@msg | "name" => "aligned"}
    assert {:patch, %{"dispatch" => cleared}, _} = Flight.report(final, msg, :live)
    assert String.ends_with?(cleared, "/cleared")

    for bad <- [
          at_phase("inbound", 375, -1.65, "gripped"),
          at_phase("inbound", 415, -3.0, "gripped"),
          put_in(final, [:entities, "dredger-07", "motion", "p"], [-90, 415, 55]),
          put_in(final, [:entities, "dredger-07", "motion", "w"], [0.001, 0, 0]),
          put_in(final, [:entities, "dredger-07", "fields", "fragment"], "broken")
        ] do
      assert {^bad, "hold"} = Flight.report(bad, msg, :live)
    end
  end
end
