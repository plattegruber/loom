defmodule Loom.FlightTest do
  use ExUnit.Case
  alias Loom.{Flight, Snapshot, Watch}

  test "no clock can grant contact or release, even after a watch restart" do
    path = Path.join(System.tmp_dir!(), "flight-#{System.unique_integer([:positive])}.json")
    on_exit(fn -> File.rm(path) end)
    t = 1_000
    w = Loom.Universe.new(t)
    Snapshot.save!(path, w)
    opts = [physical: true, path: path, automatic: false, clock: fn -> t + 200 end]
    {:ok, p} = Watch.start_link(opts)
    [s | _] = Watch.read(p).skiffs
    tag = Flight.visit(s)
    assert s.activity.phase == :approaching and is_nil(s.activity.due_at)
    assert :hold == GenServer.call(p, {:flight, tag, "lane_clear"})
    assert :confirmed == GenServer.call(p, {:flight, tag, "docked"})
    GenServer.stop(p)
    {:ok, p} = Watch.start_link(Keyword.put(opts, :clock, fn -> t + 999 end))
    assert :hold == GenServer.call(p, {:flight, tag, "docked"})
    w = Watch.read(p)
    assert Loom.Mass.to_kg(w.argosy.delivered) == 40 and w.argosy.departures == 0
    assert Enum.at(w.skiffs, 6).activity.phase == :waiting
    away = Flight.visit(hd(w.skiffs))
    assert :confirmed == GenServer.call(p, {:flight, away, "lane_clear"})
    assert :hold == GenServer.call(p, {:flight, away, "lane_clear"})
    assert Loom.Skiff.berth(Enum.at(Watch.read(p).skiffs, 6)) == 1
    assert Watch.read(p).argosy.departures == 1
    GenServer.stop(p)
  end
end
