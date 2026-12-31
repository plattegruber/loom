defmodule Loom.RadioTest do
  use ExUnit.Case, async: true
  alias Loom.{Argosy, BerthRegister, Flight, Mass, QuayRadio, Radio, Skiff, Snapshot, Vehicle}
  alias Loom.Radio.{Receiver, Frequency}
  @moduletag :tmp_dir

  test "five simultaneous calls, one controller, five distinct grants, no early movement" do
    w = QuayRadio.drill(100)
    assert length(w.air.pending) == 5
    assert Enum.all?(w.air.pending, &(&1.start == 100 and &1.finish == 103))
    assert Flight.advance(w, 102) == w
    assert BerthRegister.customers(w) == []
    reserved = Flight.advance(w, 103)
    grants = reserved.air.pending
    assert Enum.map(grants, & &1.ship) == [1, 2, 3, 4, 5]
    assert Enum.map(grants, & &1.start) == [103, 107, 111, 115, 119]
    assert Enum.map(grants, & &1.finish) == [107, 111, 115, 119, 123]
    assert Enum.all?(reserved.skiffs, &is_nil(Skiff.berth(&1)))
    assert BerthRegister.promised_kg(BerthRegister.customers(reserved)) == 575
    assert Argosy.assign_hangars(reserved) == reserved

    for tx <- grants do
      before = Flight.advance(reserved, tx.finish + 1)
      ship = Enum.find(before.skiffs, &(&1.id == tx.ship))
      assert Skiff.berth(ship) == nil
      assert :hold == Flight.settle(before, Flight.visit(ship), "docked", before.at)
      after_ack = Flight.advance(before, tx.finish + 2)
      assert Skiff.berth(Enum.find(after_ack.skiffs, &(&1.id == tx.ship))) == tx.lane
    end

    final = Flight.advance(w, 125)
    assert Enum.map(final.skiffs, &Skiff.berth/1) == [1, 2, 3, 4, 5]
    assert final.air.open == [] and final.air.pending == []
    assert length(final.air.history) == 15
    assert final.argosy.tank == w.argosy.tank
    assert Enum.all?(final.skiffs, &(Vehicle.fuel(&1.vehicle) == Mass.kg(85)))
    assert final == Enum.reduce(100..125, w, fn t, acc -> Flight.advance(acc, t) end)
  end

  test "a listener hears only the tuned frequency, gets partial speech and cannot use another grant" do
    w = QuayRadio.drill(100) |> Flight.advance(103)
    [first | _] = w.air.pending
    assert Frequency.band(Radio.calls()) == :vhf
    assert Frequency.band(Radio.tower()) == :uhf
    assert Radio.receive_at(Receiver.tune(1, [Radio.tower()]), first, 106) == :speaking
    assert Radio.receive_at(Receiver.tune(1, [Radio.tower()]), first, 107) == :addressed
    assert Radio.receive_at(Receiver.tune(2, [Radio.tower()]), first, 107) == :overheard
    assert Radio.receive_at(Receiver.tune(2, [Frequency.khz(402_251)]), first, 107) == :silent
    assert Radio.receive_at(Receiver.tune(2, [Radio.calls()]), first, 107) == :silent
    refute Radio.words(first, 104) =~ "01. Confirm"
    assert Radio.words(first, first.finish) == Radio.text(first)
    [one, two | _] = Flight.advance(w, 109).skiffs
    assert Skiff.berth(one) == 1 and is_nil(Skiff.berth(two))
  end

  test "the range edge includes the last metre and excludes distant eavesdroppers" do
    rx = Receiver.tune(2, [Radio.calls()])
    a = Radio.survey(%Radio{}, %{0 => [0, 0, 0], 1 => [10000, 0, 0], 2 => [-1, 0, 0]})
    assert Radio.reachable?(a, 1)
    [tx] = Radio.speak(a, :request, 1, nil, 0, [1, 2]).pending
    assert Radio.receive_at(rx, tx, 99) == :silent
    refute Radio.reachable?(Radio.survey(a, %{0 => [0, 0, 0], 1 => [10000, 1, 0]}), 1)
  end

  test "a reboot at any second preserves words, speaker order, grants and receipts", %{
    tmp_dir: dir
  } do
    w = QuayRadio.drill(100)
    path = Path.join(dir, "shift.json")
    final = Flight.advance(w, 130)

    for t <- 100..126 do
      at = Flight.advance(w, t)
      Snapshot.save!(path, at)
      back = Snapshot.load!(path, t)
      assert back == at
      assert Flight.advance(back, 130) == final
    end
  end

  test "a held caller gets one standby and later one clearance when the tank is filled" do
    w = QuayRadio.drill(100)
    empty = put_in(w.argosy.tank, Loom.Tank.new(0))
    waiting = Flight.advance(empty, 140)
    assert length(waiting.air.history) == 10
    assert Enum.count(waiting.air.history, &(&1.kind == :stand_by)) == 5
    assert Enum.all?(waiting.skiffs, &is_nil(Skiff.berth(&1)))
    {:ok, full} = Argosy.receive_batch(waiting, 1, :to_capacity, 140)
    assert length(full.air.pending) == 5
    assert Argosy.assign_hangars(full) == full
    assert length(Flight.advance(full, 180).air.history) == 20
  end
end
