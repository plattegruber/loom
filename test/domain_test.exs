defmodule Loom.DomainTest do
  use ExUnit.Case, async: true

  alias Loom.{
    BerthRegister,
    Flight,
    FuelTank,
    Maintenance,
    Mass,
    Post,
    Pump,
    Refueling,
    Skiff,
    Snapshot,
    Universe,
    Vehicle
  }

  @moduletag :tmp_dir

  test "a visit cannot skip a grant, reconnect a live pump or record fuel after release" do
    waiting = Refueling.request(1)
    inbound = Refueling.reserve(waiting, 2)
    connected = Refueling.connect(inbound, 3)
    departing = Refueling.record(connected, Mass.kg(4), 5, true)

    # Also exercise rejection at runtime when the call comes from a dynamic event.
    for {command, args} <- [
          {:connect, [waiting, 2]},
          {:reserve, [waiting, 0]},
          {:connect, [%{inbound | reservation: nil}, 3]},
          {:connect, [connected, 4]},
          {:record, [departing, Mass.kg(4), 6, true]}
        ] do
      assert_raise FunctionClauseError, fn -> apply(Refueling, command, args) end
    end
  end

  test "invalid burn reports leave the vehicle and its last valid meters alone" do
    w = Universe.new(0) |> Maintenance.install()
    assert Map.has_key?(w.maintenance, "welder-01")

    for {total, main} <- [{-0.0001, 0}, {1, -0.0001}, {nil, 0}, {1, "2"}] do
      sample = %{"fields" => %{"meter" => total, "main" => main}}
      assert Maintenance.meter(w, %{"welder-01" => sample}) == w
    end
  end

  test "kilograms and grams have one exact representation, including at the one gram boundary" do
    assert Mass.kg(1.234) == Mass.grams(1234)
    assert Mass.kg(0.0005) == Mass.grams(1)

    for g <- [0, 1, 999, 1000, 199_999, 600_000_000] do
      assert Mass.kg(Mass.to_kg(Mass.grams(g))) == Mass.grams(g)
    end

    for bad <- [-1, -0.00001, "1", nil], do: assert_raise(ArgumentError, fn -> Mass.kg(bad) end)
    for bad <- [-1, 1.5, "2", nil], do: assert_raise(ArgumentError, fn -> Mass.grams(bad) end)
    assert_raise ArgumentError, fn -> Mass.subtract(Mass.grams(1), Mass.grams(2)) end
    assert_raise ArgumentError, fn -> Pump.new(Mass.grams(0)) end
    assert_raise ArgumentError, fn -> Vehicle.new(Mass.kg(0), Skiff.new(1).vehicle.tank) end
    assert_raise FunctionClauseError, fn -> FuelTank.new(200, Mass.kg(5)) end
    assert_raise FunctionClauseError, fn -> Vehicle.meter(Skiff.new(1).vehicle, 1) end
  end

  test "pumps respect stock, order and time and cannot create or lose a gram" do
    for rate <- [2, 40],
        stock <- [0, 1, 20_544, 100_000],
        need <- [0, 123, 45500],
        time <- [0, 1, 2, 14] do
      pump = Pump.new(Mass.kg(rate))
      from = FuelTank.new(Mass.kg(100), Mass.grams(stock))
      to = FuelTank.new(Mass.kg(100), Mass.grams(100_000 - need))
      amount = Pump.amount(pump, time, FuelTank.space(to), from.remaining)
      assert Mass.to_grams(amount) == Enum.min([stock, need, rate * time * 1000])

      assert Mass.add(from.remaining, to.remaining) ==
               Mass.add(
                 FuelTank.debit(from, amount).remaining,
                 FuelTank.credit(to, amount).remaining
               )
    end

    assert_raise ArgumentError, fn -> FuelTank.new(Mass.grams(1), Mass.grams(2)) end

    assert_raise ArgumentError, fn ->
      FuelTank.credit(Skiff.new(1).vehicle.tank, Mass.grams(1))
    end
  end

  test "a single gram of supply decides whether a second approach is safe" do
    s = Skiff.new(1) |> Skiff.with_fuel(Mass.grams(199_900))
    r = Skiff.new(2) |> Skiff.with_fuel(Mass.grams(199_800))
    first = %{s | activity: Refueling.request(0) |> Refueling.reserve(1)}
    second = %{r | activity: Refueling.request(1)}
    assert {:ok, 2} = BerthRegister.clearance([first, second], second, 0.3)
    assert {:error, :insufficient_fuel} = BerthRegister.clearance([first, second], second, 0.299)
  end

  test "emergency mobility cannot create debt on the next fill for any local engine meter" do
    for v <- [
          Skiff.new(1).vehicle,
          Maintenance.vehicle("dt-01", 5000, 0),
          Maintenance.vehicle("welder-01", 1000, 0)
        ] do
      dry = Vehicle.meter(v, Mass.kg(999))
      assert dry.tank.remaining == Mass.grams(0)
      charged = Vehicle.refuel(dry, Mass.kg(1))
      assert Vehicle.meter(charged, Mass.kg(998)) == charged
      assert Vehicle.meter(charged, Mass.kg(999)) == charged
      assert Vehicle.meter(charged, Mass.kg(999.001)).tank.remaining == Mass.grams(999)
    end
  end

  test "the rack approach survives a visit on the opposite side, including a reload", %{
    tmp_dir: dir
  } do
    w = Universe.new(10)
    s = hd(w.skiffs)

    visit =
      Refueling.request(20)
      |> Refueling.reserve(5)
      |> Refueling.connect(22)
      |> Refueling.record(Mass.kg(40), 23, true)

    ship = Skiff.clear_lane(%{s | activity: visit})
    assert ship.pilot.last_berth == 5
    assert Post.rack_approach(ship) == Post.rack_approach(s)
    assert Skiff.berth(ship) == nil
    path = Path.join(dir, "shift.json")
    world = Universe.replace(w, ship)
    Snapshot.save!(path, world)
    assert Snapshot.load!(path, 100) == world
    assert Flight.visit(ship) == "1/on_route/0/0/1/0/1"
  end

  test "legacy saves derive a rack approach once and preserve an interrupted transfer", %{
    tmp_dir: dir
  } do
    w = Universe.new(100)
    first = hd(w.skiffs)
    w = Loom.Propellant.contact(w, first, 112) |> Flight.advance(114)
    path = Path.join(dir, "v1.json")
    Snapshot.save!(path, w)
    old = Jason.decode!(File.read!(path))

    old =
      update_in(old, ["world", "skiffs"], fn [a | tail] ->
        [
          a
          |> Map.drop(["rack_approach", "last_fill_g", "receipt_pickup"])
          |> Map.put("last_bay", 6)
          | tail
        ]
      end)

    File.write!(path, Jason.encode!(old))
    back = Snapshot.load!(path, 115)
    ship = hd(back.skiffs)
    assert Post.rack_approach(ship) == 6
    assert ship.activity.request.requested_at == 100
    assert ship.activity.reservation.hangar_id == 1
    assert ship.activity.transfer.loaded == Mass.kg(4)
    assert ship.activity.transfer.pump_at == 114
    assert Flight.advance(back, 114) == back
    assert Flight.advance(back, 115).argosy.delivered == Mass.kg(6)
    assert ship.current_delivery == first.current_delivery
    assert ship.last_receipt == nil
  end

  test "a receipt remembers the completed job while the hull takes another", %{tmp_dir: dir} do
    w = Universe.new(0)
    s = %{hd(w.skiffs) | activity: %Loom.MailRun{}}
    {:ok, loaded} = Post.settle(w, s, "collected", 12)
    {:ok, done} = Post.settle(loaded, hd(loaded.skiffs), "delivered", 41)
    ship = hd(done.skiffs)
    assert ship.last_receipt.payload_id == Post.label(s)
    assert ship.last_receipt.picked_at == 12
    assert ship.last_receipt.delivered_at == 41
    refute ship.current_delivery.picked_at
    refute ship.cargo.payload
    refute ship.current_delivery == s.current_delivery
    path = Path.join(dir, "receipt.json")
    Snapshot.save!(path, done)
    assert Snapshot.load!(path, 100) == done
  end
end
