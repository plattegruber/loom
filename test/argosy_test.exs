defmodule Loom.ArgosyTest do
  use ExUnit.Case, async: true
  alias Loom.{Argosy, BerthRegister, Skiff, Tank}

  test "eight simultaneous radio calls fill six lanes and leave two Skiffs in order" do
    world = Loom.Universe.new(0)
    assert Enum.map(world.skiffs, &Loom.Skiff.berth/1) == [1, 2, 3, 4, 5, 6, nil, nil]
    assert Enum.map(BerthRegister.queue(world.skiffs), & &1.id) == [7, 8]
    assert length(world.radio) == 16
    assert [%{skiff_id: 8, from: "Watch"}, %{skiff_id: 7, from: "Watch"} | _] = world.radio
    assert hd(world.radio).text =~ "hold outside the lanes"
    assert BerthRegister.promised_kg(world.skiffs) == 390

    assert {:error, :occupied} =
             BerthRegister.clearance(world.skiffs, Enum.at(world.skiffs, 6), 48_000)
  end

  test "a ship holds its berth through departure, then the first caller inherits it" do
    world = Loom.Universe.new(0)
    assert hd(Loom.Timetable.advance(world, 11).skiffs).activity.phase == :fueling
    departing = Loom.Timetable.advance(world, 31)
    assert hd(departing.skiffs).activity.phase == :departing
    assert Loom.Tank.stock_kg(departing.argosy.tank) == 47_960
    assert departing.argosy.gauge == %{fuel_kg: 47_960, at: 31}
    assert Loom.Timetable.advance(departing, 31) == departing
    assert Enum.at(Loom.Timetable.advance(world, 40).skiffs, 6).activity.phase == :waiting
    cleared = Loom.Timetable.advance(world, 41)
    assert hd(cleared.skiffs).activity.phase == :on_route
    assert Loom.Skiff.berth(Enum.at(cleared.skiffs, 6)) == 1
    assert [%{id: 8}] = BerthRegister.queue(cleared.skiffs)
  end

  test "the gauge must cover prior commitments as well as the next request" do
    world = Loom.Universe.new(0)
    [first, second | _] = world.skiffs
    request = %{second | activity: Loom.Refueling.request(0)}
    assert {:error, :insufficient_fuel} = BerthRegister.clearance([first, request], request, 89)
    assert {:ok, 2} = BerthRegister.clearance([first, request], request, 90)
  end

  test "transfers conserve mass and refuse a short fill at every valid Skiff fuel level" do
    for kg <- 0..200 do
      skiff = Skiff.with_fuel(Skiff.new(1), Loom.Mass.kg(kg))
      assert {:ok, tank, full} = Tank.transfer(Tank.new(200), skiff)
      assert Loom.Vehicle.fuel(full.vehicle) == Loom.Mass.kg(200)

      assert Loom.Mass.add(Loom.Vehicle.fuel(full.vehicle), tank.contents.remaining) ==
               Loom.Mass.kg(kg + 200)

      if kg < 200 do
        assert {:error, :insufficient_fuel} = Tank.transfer(Tank.new(199 - kg), skiff)
      end
    end
  end

  test "one large time step and irregular steps produce the same world without duplicate claims" do
    initial = Loom.Universe.new(200)

    final =
      Enum.reduce(200..3800//3, initial, fn now, world ->
        next = Loom.Timetable.advance(world, now)
        lanes = next.skiffs |> Enum.map(&Loom.Skiff.berth/1) |> Enum.reject(&is_nil/1)
        assert lanes == Enum.uniq(lanes)
        assert Loom.Tank.stock_kg(next.argosy.tank) >= BerthRegister.promised_kg(next.skiffs)

        assert Loom.Tank.stock_kg(next.argosy.tank) + Loom.Mass.to_kg(next.argosy.delivered) ==
                 48_000

        next
      end)

    assert final == Loom.Timetable.advance(initial, 3800)
    assert Loom.Timetable.advance(final, 1000) == final
    assert length(final.radio) == 60
  end

  test "an exhausted quay waits for a numbered supply batch and rejects duplicates" do
    stopped = Loom.Timetable.advance(Loom.Universe.new(0), 86_400)
    assert Loom.Timetable.next_deadline(stopped) == nil
    assert length(BerthRegister.queue(stopped.skiffs)) == 8
    assert {:error, :tank_full} = Argosy.receive_batch(stopped, 1, 60_001, 86_400)
    assert {:error, :invalid_quantity} = Argosy.receive_batch(stopped, 1, -1, 86_400)
    assert {:ok, supplied} = Argosy.receive_batch(stopped, 1, 12_000, 86_400)
    assert length(BerthRegister.queue(supplied.skiffs)) == 2
    assert {:error, :unexpected_batch} = Argosy.receive_batch(supplied, 1, 12_000, 86_400)
  end
end
