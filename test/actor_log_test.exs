defmodule Loom.ActorLogTest do
  use ExUnit.Case, async: true
  import ExUnit.CaptureLog
  alias Loom.{ActorLog, RingLine, Universe, Watch}

  @moduletag :tmp_dir

  defp rows(path), do: File.stream!(ActorLog.path(path)) |> Enum.map(&Jason.decode!/1)

  test "the watch journals committed transitions, not polls or restarts", %{tmp_dir: dir} do
    path = Path.join(dir, "shift")
    opts = [path: path, physical: true, automatic: false, clock: fn -> 100 end]
    {:ok, pid} = Watch.start_link(opts)
    :ok = GenServer.call(pid, {:tanker_receipts, "B2;L1"})
    GenServer.cast(pid, {:installed, %{{3, 2} => 100}})
    :ok = Watch.tick(pid)
    before = rows(path)

    assert ["tanker-1", "tanker-2"] ==
             for(%{"event" => "tanker"} = row <- before, do: row["actor_id"])

    assert %{"actor_id" => id, "event" => "installed", "pitch" => 3, "operation" => 2} =
             List.last(before)

    assert id == RingLine.id()
    GenServer.stop(pid)
    {:ok, pid} = Watch.start_link(opts)
    :ok = GenServer.call(pid, {:tanker_receipts, "B2;L1"})
    GenServer.stop(pid)
    assert before == rows(path)
  end

  test "a courier keeps its public id and payload reference without a raw world dump", %{
    tmp_dir: dir
  } do
    path = Path.join(dir, "shift")
    w = Universe.new(100)
    assert :ok = ActorLog.record(path, w, w)
    refute File.exists?(ActorLog.path(path))
    assert :ok = ActorLog.record(path, %{w | skiffs: []}, w)
    [first | _] = rows(path)
    assert %{"actor_id" => "skiff-01", "event" => "activity", "at" => 100} = first
    assert first["delivery"] && first["payload"]
    refute Map.has_key?(first, "vehicle")
    assert {:ok, _, 0} = DateTime.from_iso8601(first["recorded_at"])
  end

  test "the private lookup reads both sides across rotation, excluding similar ids", %{
    tmp_dir: dir
  } do
    path = Path.join(dir, "shift")
    assert [] == ActorLog.recent(path, "dt-8171", 5)

    write = fn suffix, rows ->
      File.write!(ActorLog.path(path) <> suffix, [Enum.map(rows, &[Jason.encode!(&1), "\n"]), "{"])
    end

    write.(".1", [
      %{actor_id: "dt-8171", seq: 1},
      %{actor_id: "argosy", peer_id: "dt-8171", seq: 2}
    ])

    write.("", [%{actor_id: "dt-8171", seq: 3}, %{actor_id: "dt-81711", seq: 4}])
    assert Enum.map(ActorLog.recent(path, "dt-8171", 2), & &1["seq"]) == [2, 3]
  end

  test "a single older generation and a failed append do not affect the watch", %{tmp_dir: dir} do
    path = Path.join(dir, "shift")
    log = ActorLog.path(path)
    File.write!(log <> ".1", "older")
    File.write!(log, :binary.copy("x", 8 * 1024 * 1024))
    assert :ok = ActorLog.installed(path, %{{10, 1} => 103})
    assert File.stat!(log <> ".1").size == 8 * 1024 * 1024
    assert [%{"at" => 103}] = rows(path)
    blocked = Path.join(dir, "no-folder/state")

    warning =
      capture_log(fn ->
        for _ <- 1..2, do: assert(:ok == ActorLog.installed(blocked, %{{10, 1} => 103}))
      end)

    assert length(Regex.scan(~r/Actor log unavailable/, warning)) == 1
    refute warning =~ dir
  end
end
