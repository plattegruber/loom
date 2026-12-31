defmodule Loom.PropellantTest do
  use ExUnit.Case
  alias Loom.{Argosy, Flight, Propellant, Snapshot}

  defp patrol do
    w = Loom.Universe.new(100)
    s = hd(w.skiffs)

    %{
      w
      | radio: [],
        skiffs: [
          %{s | activity: %Loom.MailRun{}} |> Loom.Skiff.with_fuel(Loom.Mass.kg(200))
        ]
    }
  end

  test "burn comes from cumulative meter, not mail time, including after a reconnect" do
    w = patrol()
    assert Flight.advance(w, 10_000) == w
    w = Propellant.meter(w, %{1 => 109_999}, 10_001)
    assert Loom.Vehicle.fuel(hd(w.skiffs).vehicle) == Loom.Mass.kg(90.001)
    assert hd(w.skiffs).activity.phase == :on_route
    assert Propellant.meter(w, %{1 => 109_999}, 10_002) == w
    assert Propellant.meter(w, %{1 => 90_000}, 10_002) == w
    next = Propellant.meter(w, %{1 => 110_000}, 10_003)
    assert hd(next.skiffs).activity.phase == :waiting
    assert Propellant.meter(next, %{1 => 110_000}, 10_004) == next
    next = Flight.advance(next, 10_012)
    assert hd(next.skiffs).activity.phase == :approaching
    assert Loom.Skiff.berth(hd(next.skiffs)) == 1
    assert hd(next.skiffs).activity.due_at == nil
    assert Propellant.meter(next, %{1 => 110_000}, 10_013) == next

    assert Loom.Vehicle.fuel(hd(Propellant.meter(next, %{1 => 230_000}, 10_014).skiffs).vehicle) ==
             Loom.Mass.kg(0)
  end

  test "the low test is a one-shot demand, not a debit on Argosy" do
    w = patrol()
    {:ok, next} = Propellant.test_low(w, 1, 101)
    assert next.argosy.tank == w.argosy.tank
    assert Loom.Vehicle.fuel(hd(next.skiffs).vehicle) == Loom.Mass.kg(5)
    assert :hold == Propellant.test_low(next, 1, 101)
    assert :hold == Propellant.test_low(next, 999, 102)
    assert next.argosy.departures == 0
    assert length(next.radio) == 1
    assert length(Flight.advance(next, 110).radio) == 4
  end

  test "partial last second, restart and repeated meter conserve every gram" do
    w = Propellant.meter(patrol(), %{1 => 110_345}, 91) |> Flight.advance(101)
    {:ok, docked} = Flight.settle(w, Flight.visit(hd(w.skiffs)), "docked", 102)
    assert hd(docked.skiffs).activity.due_at == 158
    half = Flight.advance(docked, 122)

    assert Loom.Mass.to_kg(half.argosy.delivered) == 40 and
             Loom.Tank.stock_kg(half.argosy.tank) == 47_960

    assert Loom.Vehicle.fuel(hd(half.skiffs).vehicle) == Loom.Mass.kg(129.655)
    assert Flight.advance(half, 122) == half
    path = Path.join(System.tmp_dir!(), "meter-#{System.unique_integer([:positive])}.json")
    on_exit(fn -> File.rm(path) end)
    Snapshot.save!(path, half)
    full = Snapshot.load!(path, 150) |> Flight.advance(999)
    assert full == Flight.advance(docked, 999)
    assert Loom.Vehicle.fuel(hd(full.skiffs).vehicle) == Loom.Mass.kg(200)
    assert Loom.Mass.to_kg(full.argosy.delivered) == 110.345
    assert Loom.Tank.stock_kg(full.argosy.tank) == 47_889.655
    assert hd(full.skiffs).activity.phase == :departing
    assert full == Propellant.meter(full, %{1 => 110_345}, 1000)
    assert :hold == Flight.settle(full, Flight.visit(hd(w.skiffs)), "docked", 1001)
  end

  test "dry station pauses the pump, refill cannot retrospectively supply a shortfall" do
    {:ok, w} = Propellant.test_low(patrol(), 1, 92)
    w = Flight.advance(w, 101)
    {:ok, w} = Flight.settle(w, Flight.visit(hd(w.skiffs)), "docked", 102)
    w = Flight.advance(put_in(w.argosy.tank, Loom.Tank.new(3.1)), 200)

    assert Loom.Tank.stock_kg(w.argosy.tank) == 0 and
             Loom.Vehicle.fuel(hd(w.skiffs).vehicle) == Loom.Mass.kg(8.1)

    assert is_nil(hd(w.skiffs).activity.due_at)
    {:ok, w} = Argosy.receive_batch(w, 1, :to_capacity, 200)
    assert Loom.Vehicle.fuel(hd(Flight.advance(w, 201).skiffs).vehicle) == Loom.Mass.kg(10.1)
  end

  test "the last berth is preferred without jumping the FIFO queue" do
    w = patrol()
    s = put_in(hd(w.skiffs).pilot.last_berth, 5)
    {:ok, next} = Propellant.test_low(%{w | skiffs: [s]}, 1, 102)
    assert Loom.Skiff.berth(hd(Flight.advance(next, 111).skiffs)) == 5
  end
end
