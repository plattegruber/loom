defmodule Loom.PropellantTest do
  use ExUnit.Case
  alias Loom.{Argosy, Flight, Propellant, Snapshot}

  defp patrol do
    w = Argosy.new(100)
    s = hd(w.skiffs)

    %{
      w
      | radio: [],
        skiffs: [
          %{s | phase: :on_route, fuel_kg: 200, due_at: nil, hangar_id: nil, requested_at: nil}
        ]
    }
  end

  test "burn comes from cumulative meter, not mail time, including after a reconnect" do
    w = patrol()
    assert Flight.advance(w, 10_000) == w
    w = Propellant.meter(w, %{1 => 109_999}, 10_001)
    assert hd(w.skiffs).fuel_kg == 90.001
    assert hd(w.skiffs).phase == :on_route
    assert Propellant.meter(w, %{1 => 109_999}, 10_002) == w
    assert Propellant.meter(w, %{1 => 90_000}, 10_002) == w
    next = Propellant.meter(w, %{1 => 110_000}, 10_003)
    assert hd(next.skiffs).phase == :approaching
    assert hd(next.skiffs).hangar_id == 1
    assert hd(next.skiffs).due_at == nil
    assert Propellant.meter(next, %{1 => 110_000}, 10_004) == next
    assert hd(Propellant.meter(next, %{1 => 230_000}, 10_005).skiffs).fuel_kg == 0
  end

  test "the low test is a one-shot demand, not a debit on Argosy" do
    w = patrol()
    {:ok, next} = Propellant.test_low(w, 1, 101)
    assert next.tank == w.tank
    assert hd(next.skiffs).fuel_kg == 5
    assert :hold == Propellant.test_low(next, 1, 101)
    assert :hold == Propellant.test_low(next, 999, 102)
    assert next.departures == 0
    assert length(next.radio) == 3
  end

  test "partial last second, restart and repeated meter conserve every gram" do
    w = Propellant.meter(patrol(), %{1 => 110_345}, 101)
    {:ok, docked} = Flight.settle(w, Flight.visit(hd(w.skiffs)), "docked", 102)
    assert hd(docked.skiffs).due_at == 158
    half = Flight.advance(docked, 122)
    assert half.delivered_kg == 40 and half.tank.fuel_kg == 47_960
    assert hd(half.skiffs).fuel_kg == 129.655
    assert Flight.advance(half, 122) == half
    path = Path.join(System.tmp_dir!(), "meter-#{System.unique_integer([:positive])}.json")
    on_exit(fn -> File.rm(path) end)
    Snapshot.save!(path, half)
    full = Snapshot.load!(path, 150) |> Flight.advance(999)
    assert full == Flight.advance(docked, 999)
    assert hd(full.skiffs).fuel_kg == 200
    assert full.delivered_kg == 110.345
    assert full.tank.fuel_kg == 47_889.655
    assert hd(full.skiffs).phase == :departing
    assert full == Propellant.meter(full, %{1 => 110_345}, 1000)
    assert :hold == Flight.settle(full, Flight.visit(hd(w.skiffs)), "docked", 1001)
  end

  test "dry station pauses the pump, refill cannot retrospectively supply a shortfall" do
    {:ok, w} = Propellant.test_low(patrol(), 1, 102)
    {:ok, w} = Flight.settle(w, Flight.visit(hd(w.skiffs)), "docked", 102)
    w = Flight.advance(%{w | tank: %{w.tank | fuel_kg: 3.1}}, 200)
    assert w.tank.fuel_kg == 0 and hd(w.skiffs).fuel_kg == 8.1
    assert is_nil(hd(w.skiffs).due_at)
    {:ok, w} = Argosy.receive_batch(w, 1, :to_capacity, 200)
    assert hd(Flight.advance(w, 201).skiffs).fuel_kg == 10.1
  end

  test "the last berth is preferred without jumping the FIFO queue" do
    w = patrol()
    s = %{hd(w.skiffs) | last_bay: 5}
    {:ok, next} = Propellant.test_low(%{w | skiffs: [s]}, 1, 102)
    assert hd(next.skiffs).hangar_id == 5
  end
end
