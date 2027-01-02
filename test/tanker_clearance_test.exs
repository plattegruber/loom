defmodule Loom.TankerClearanceTest do
  use ExUnit.Case, async: true

  alias Loom.{
    Argosy,
    BerthRegister,
    FuelNet,
    FuelTank,
    Mass,
    Refueling,
    Skiff,
    Snapshot,
    Tank,
    Tanker,
    TankerClearance,
    Universe,
    Vehicle
  }

  defp hold(id) do
    s = Tanker.new(id)

    %{
      s
      | mode: :returning,
        leg: 4,
        cargo: FuelTank.debit(s.cargo, s.cargo.remaining),
        vehicle: Vehicle.meter(s.vehicle, Mass.kg(20))
    }
  end

  defp watch do
    %{
      Universe.new(100)
      | skiffs: [],
        fuel_net: FuelNet.new(),
        tankers: %{1 => hold(1), 2 => hold(2)}
    }
  end

  @tag :tmp_dir
  test "the world snapshot retains a pending readback and both queue positions", %{tmp_dir: dir} do
    w = watch() |> TankerClearance.advance(100) |> TankerClearance.advance(107)
    assert [%{kind: :readback}] = w.tanker_clearance.air.pending
    path = Path.join(dir, "holding.json")
    Snapshot.save!(path, w)
    saved = Snapshot.load!(path, 110)
    assert saved.tanker_clearance == w.tanker_clearance
    assert saved.tankers == w.tankers
    assert TankerClearance.advance(saved, 110).tankers[1].mode == :approaching
  end

  defp reboot(w) do
    saved = w.tanker_clearance |> TankerClearance.encode() |> Jason.encode!() |> Jason.decode!()
    %{w | tanker_clearance: TankerClearance.restore(saved)} |> TankerClearance.validate!()
  end

  defp skiff(id, at) do
    s = Skiff.new(id) |> Skiff.with_fuel(Mass.kg(80))
    %{s | activity: Refueling.request(at)}
  end

  defp welder(step) do
    %{
      "welder-01" => %{
        "id" => "welder-01",
        "requested" => 90,
        "step" => step,
        "vehicle" => Loom.Maintenance.vehicle("welder-01", 4000, 0),
        "since" => 90,
        "seq" => 1
      }
    }
  end

  test "no claims before a request arrives, one grant through readback and reboot" do
    sent = TankerClearance.advance(watch(), 100)
    assert BerthRegister.customers(sent) == []
    [first, second] = sent.tanker_clearance.air.pending
    assert first.finish == second.finish
    held = TankerClearance.advance(sent, first.finish)

    assert [%{phase: :reserved, id: "tanker-1", hangar_id: 1}, %{phase: :waiting, id: "tanker-2"}] =
             BerthRegister.customers(held)

    assert BerthRegister.promised_kg(BerthRegister.customers(held)) == 2320
    assert held.tankers[1].mode == :returning
    [grant] = held.tanker_clearance.air.pending
    readback = TankerClearance.advance(held, grant.finish)
    assert readback.tankers[1].mode == :returning
    [ack] = readback.tanker_clearance.air.pending
    assert ack.kind == :readback
    final = TankerClearance.advance(sent, ack.finish)
    assert final.tankers[1].mode == :approaching
    assert final.tankers[2].mode == :returning
    assert final.tanker_clearance.air.pending == []
    assert final.argosy.tank == sent.argosy.tank

    for t <- 100..ack.finish do
      interim = TankerClearance.advance(sent, t)
      assert reboot(interim) == interim
      assert TankerClearance.advance(reboot(interim), ack.finish) == final
    end
  end

  test "Welder or skiff in H01 holds both tankers outside until departure" do
    busy = skiff(1, 90)
    docked = %{busy | activity: Refueling.reserve(busy.activity, 1)}

    for w <- [%{watch() | maintenance: welder("dock")}, %{watch() | skiffs: [docked]}] do
      queued = w |> TankerClearance.advance(100) |> TankerClearance.advance(120)
      assert length(BerthRegister.queue(BerthRegister.customers(queued))) == 2
      assert queued.tanker_clearance.air.pending == []
      free = %{queued | skiffs: [], maintenance: %{}}

      assert [%{kind: :clearance, to: 1}] =
               Argosy.assign_hangars(free).tanker_clearance.air.pending
    end
  end

  test "the register protects H01 from the Welder, a skiff and the second tanker through withdrawal" do
    reserved = watch() |> TankerClearance.advance(100) |> TankerClearance.advance(105)

    w =
      %{reserved | skiffs: [skiff(1, 110)], maintenance: welder("waiting")}
      |> Argosy.assign_hangars()

    assert w.maintenance["welder-01"]["step"] == "waiting"
    assert Skiff.berth(hd(w.skiffs)) == 2
    approaching = TankerClearance.advance(w, 120)
    at_pump = put_in(approaching.tankers[1].mode, :loading)
    assert BerthRegister.promised_kg(BerthRegister.customers(at_pump)) == 2020 + 120
    leaving = put_in(at_pump.tankers[1].mode, :departing)
    assert BerthRegister.promised_kg(BerthRegister.customers(leaving)) == 120
    assert Argosy.assign_hangars(leaving).maintenance["welder-01"]["step"] == "waiting"
    clear = put_in(leaving.tankers[1].mode, :outbound) |> TankerClearance.advance(130)
    assert clear.maintenance["welder-01"]["step"] == "gallery"
    assert clear.tankers[2].mode == :returning
    assert Map.keys(clear.tanker_clearance.orders) == [2]
  end

  test "a one gram shortfall leaves H02 usable and a later credit can admit the first tanker" do
    poor = put_in(watch().argosy.tank, Tank.new(2319.999))
    queued = poor |> TankerClearance.advance(100) |> TankerClearance.advance(120)
    assert queued.tanker_clearance.air.pending == []
    assert BerthRegister.promised_kg(BerthRegister.customers(queued)) == 0

    drone = %BerthRegister.Entry{
      kind: :rim_drone,
      id: 8111,
      phase: :waiting,
      lanes: [2],
      requested_at: 125,
      amount: Mass.kg(110)
    }

    assert {:ok, 2} = BerthRegister.clearance(BerthRegister.customers(queued), drone, 2319.999)
    credited = queued |> Argosy.credit(1, 1, 125) |> Argosy.assign_hangars()
    assert [%{kind: :clearance, to: 1}] = credited.tanker_clearance.air.pending

    assert {:error, :insufficient_fuel} =
             BerthRegister.clearance(BerthRegister.customers(credited), drone, 2320)
  end

  test "the second tanker gets its own readback only after the first leaves H01" do
    first = watch() |> TankerClearance.advance(100) |> TankerClearance.advance(120)
    next = put_in(first.tankers[1].mode, :outbound) |> TankerClearance.advance(150)
    assert [%{kind: :clearance, to: 2}] = next.tanker_clearance.air.pending
    assert TankerClearance.advance(reboot(next), 180).tankers[2].mode == :approaching
    assert_raise MatchError, fn -> reboot(put_in(first.tankers[1].cycle, 2)) end
    assert_raise MatchError, fn -> reboot(%{first | tanker_clearance: nil}) end
    assert_raise MatchError, fn -> reboot(%{first | maintenance: welder("dock")}) end
  end

  test "legacy watches keep their lanes and only a parked supplier with cargo can serve" do
    legacy = %{watch() | tankers: %{}}
    assert TankerClearance.advance(legacy, 200) == legacy
    assert reboot(legacy) == legacy
    assert BerthRegister.customers(legacy) == []
    assert TankerClearance.available?(Tanker.new(1))
    refute TankerClearance.available?(%{hold(1) | mode: :parked})

    for mode <- [:returning, :approaching, :loading, :departing, :outbound] do
      refute TankerClearance.available?(%{Tanker.new(2) | mode: mode})
    end
  end
end
