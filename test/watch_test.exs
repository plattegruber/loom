defmodule Loom.WatchTest do
  use ExUnit.Case, async: true
  alias Loom.{Snapshot, Watch}

  @moduletag :tmp_dir

  setup %{tmp_dir: dir} do
    time = :atomics.new(1, signed: true)
    path = Path.join(dir, "world.json")
    opts = [path: path, clock: fn -> :atomics.get(time, 1) end, automatic: false]
    %{time: time, opts: opts, path: path}
  end

  test "restarting after an outage catches up from disk exactly once", %{time: time, opts: opts} do
    watch = start_supervised!({Watch, opts})
    :atomics.put(time, 1, 31)
    assert :ok = Watch.tick(watch)
    confirmed = Watch.read(watch)
    assert Loom.Mass.to_kg(confirmed.argosy.delivered) == 40
    stop_supervised!(Watch)
    :atomics.put(time, 1, 541)
    restarted = start_supervised!({Watch, opts})
    assert Watch.read(restarted) == Loom.Timetable.advance(confirmed, 541)
    assert :ok = Watch.tick(restarted)
    assert Watch.read(restarted) == Loom.Timetable.advance(Loom.Universe.new(0), 541)
  end

  test "competing retries issue only one receipt, including after restart", %{opts: opts} do
    watch = start_supervised!({Watch, opts})

    replies =
      1..16
      |> Task.async_stream(fn _ -> Watch.receive_batch(watch, 1, 1000) end)
      |> Enum.to_list()

    assert Enum.count(replies, &(&1 == {:ok, :ok})) == 1
    assert Enum.count(replies, &(&1 == {:ok, {:error, :unexpected_batch}})) == 15
    stop_supervised!(Watch)
    restarted = start_supervised!({Watch, opts})
    assert {:error, :unexpected_batch} = Watch.receive_batch(restarted, 1, 1000)
    assert Loom.Tank.stock_kg(Watch.read(restarted).argosy.tank) == 49_000
  end

  test "refill settles due transfers first and cannot be replayed after restart", %{
    opts: opts,
    time: time
  } do
    watch = start_supervised!({Watch, opts})
    :atomics.put(time, 1, 31)
    assert :ok = Watch.receive_batch(watch, 1, :to_capacity)
    full = Watch.read(watch)
    assert Loom.Mass.to_kg(full.argosy.delivered) == 40
    assert Loom.Tank.stock_kg(full.argosy.tank) == Loom.Tank.capacity_kg(full.argosy.tank)
    assert full.argosy.gauge.fuel_kg == 60_000
    assert hd(full.radio).text == "Batch 1 received · 12040 kg"
    assert {:error, :tank_full} = Watch.receive_batch(watch, 2, :to_capacity)
    assert Watch.read(watch) == full

    stop_supervised!(Watch)
    :atomics.put(time, 1, 41)
    restarted = start_supervised!({Watch, opts})
    assert {:error, :unexpected_batch} = Watch.receive_batch(restarted, 1, :to_capacity)
    assert Watch.read(restarted) == Loom.Timetable.advance(full, 41)
  end

  test "a partial temporary write cannot displace a committed snapshot", %{path: path} do
    current = Loom.Universe.new(12)
    Snapshot.save!(path, current)
    File.write!(path <> ".tmp", "{")
    assert Snapshot.load!(path, 1000) == current
  end

  test "a future snapshot version never silently creates a new world", %{path: path} do
    File.write!(path, ~s({"version":2}))
    assert_raise ArgumentError, ~r/unsupported/, fn -> Snapshot.load!(path, 10) end
  end
end
