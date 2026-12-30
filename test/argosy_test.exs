defmodule Loom.ArgosyTest do
  use ExUnit.Case, async: true
  alias Loom.{Argosy, BerthRegister, Skiff, Tank}

  test "eight simultaneous radio calls fill six lanes and leave two Skiffs in order" do
    world = Argosy.new(0)
    assert Enum.map(world.skiffs, & &1.hangar_id) == [1, 2, 3, 4, 5, 6, nil, nil]
    assert Enum.map(BerthRegister.queue(world.skiffs), & &1.id) == [7, 8]
    assert length(world.radio) == 16
    assert [%{skiff_id: 8, from: "Watch"}, %{skiff_id: 7, from: "Watch"} | _] = world.radio
    assert hd(world.radio).text =~ "hold outside the lanes"
    assert BerthRegister.promised_kg(world.skiffs) == 390

    assert {:error, :occupied} =
             BerthRegister.clearance(world.skiffs, Enum.at(world.skiffs, 6), 48_000)
  end

  test "a ship holds its berth through departure, then the first caller inherits it" do
    world = Argosy.new(0)
    assert hd(Argosy.advance(world, 11).skiffs).phase == :fueling
    departing = Argosy.advance(world, 31)
    assert hd(departing.skiffs).phase == :departing
    assert departing.tank.fuel_kg == 47_960
    assert departing.gauge == %{fuel_kg: 47_960, at: 31}
    assert Argosy.advance(departing, 31) == departing
    assert Enum.at(Argosy.advance(world, 40).skiffs, 6).phase == :waiting
    cleared = Argosy.advance(world, 41)
    assert hd(cleared.skiffs).phase == :on_route
    assert Enum.at(cleared.skiffs, 6).hangar_id == 1
    assert [%{id: 8}] = BerthRegister.queue(cleared.skiffs)
  end

  test "the gauge must cover prior commitments as well as the next request" do
    world = Argosy.new(0)
    [first, second | _] = world.skiffs
    request = %{second | phase: :waiting, hangar_id: nil, due_at: nil}
    assert {:error, :insufficient_fuel} = BerthRegister.clearance([first, request], request, 89)
    assert {:ok, 2} = BerthRegister.clearance([first, request], request, 90)
  end

  test "transfers conserve mass and refuse a short fill at every valid Skiff fuel level" do
    for kg <- 0..200 do
      skiff = %Skiff{id: 1, fuel_kg: kg, due_at: 0}
      assert {:ok, tank, full} = Tank.transfer(%Tank{fuel_kg: 200}, skiff)
      assert full.fuel_kg == 200
      assert full.fuel_kg + tank.fuel_kg == kg + 200

      if kg < 200 do
        assert {:error, :insufficient_fuel} = Tank.transfer(%Tank{fuel_kg: 199 - kg}, skiff)
      end
    end
  end

  test "one large time step and irregular steps produce the same world without duplicate claims" do
    initial = Argosy.new(200)

    final =
      Enum.reduce(200..3800//3, initial, fn now, world ->
        next = Argosy.advance(world, now)
        lanes = next.skiffs |> Enum.map(& &1.hangar_id) |> Enum.reject(&is_nil/1)
        assert lanes == Enum.uniq(lanes)
        assert next.tank.fuel_kg >= BerthRegister.promised_kg(next.skiffs)
        assert next.tank.fuel_kg + next.delivered_kg == 48_000
        next
      end)

    assert final == Argosy.advance(initial, 3800)
    assert Argosy.advance(final, 1000) == final
    assert length(final.radio) == 60
  end

  test "an exhausted quay waits for a numbered supply batch and rejects duplicates" do
    stopped = Argosy.advance(Argosy.new(0), 86_400)
    assert Argosy.next_deadline(stopped) == nil
    assert length(BerthRegister.queue(stopped.skiffs)) == 8
    assert {:error, :tank_full} = Argosy.receive_batch(stopped, 1, 60_001, 86_400)
    assert {:error, :invalid_quantity} = Argosy.receive_batch(stopped, 1, -1, 86_400)
    assert {:ok, supplied} = Argosy.receive_batch(stopped, 1, 12_000, 86_400)
    assert length(BerthRegister.queue(supplied.skiffs)) == 2
    assert {:error, :unexpected_batch} = Argosy.receive_batch(supplied, 1, 12_000, 86_400)
  end
end
