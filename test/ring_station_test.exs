defmodule Loom.RingStationTest do
  use ExUnit.Case
  alias Loom.{Ring, RingHost, RingWatch}

  test "motion authority starts the call once, custody still requires a receipt" do
    id = RingHost.id()
    e = put_in(RingHost.initial(0), ["fields", "progress"], "8/0/0/0/0/0/0/0/0")
    status = %{at: 100_000, entities: %{id => e}, owners: %{id => :host}}
    waiting = Ring.for_pickup()
    assert {^waiting, %{locked: 0, stage: "8"}} = RingWatch.sample(waiting, status)
    live = %{status | owners: %{id => :physics}}
    {calling, _} = RingWatch.sample(waiting, live)
    assert calling.pending.kind == :request
    assert Ring.instruction(calling) == "waiting"
    {sent, row} = RingWatch.sample(calling, %{live | at: 150_000})
    assert length(sent.log) == 4
    assert Ring.instruction(sent) == Ring.pickup(1)
    assert is_nil(row.load)
    assert row.fuel_g == List.duplicate(110_000, 8)
    assert {^sent, _} = RingWatch.sample(sent, %{status | at: 200_000})
  end
end
