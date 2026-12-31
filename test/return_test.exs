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
      t = Return.initial(10_000, bp) |> watch() |> Return.survey()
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
    tug = Return.initial(10_000, 1610)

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
    assert after_stop.stern["closed"] and after_stop.stern["stopped"]
    assert after_stop.tank == before.tank
    assert after_stop.skiffs == before.skiffs
    assert Enum.count(after_stop.radio, &String.starts_with?(&1.text, "Holding outside")) == 1
    GenServer.stop(w)
  end
end
