defmodule Loom.InboundTest do
  use ExUnit.Case, async: true
  alias Loom.{Inbound, Return}

  defp dot(x, y), do: Enum.zip_with(x, y, &Kernel.*/2) |> Enum.sum()

  test "independent lane draws use the sky away from Jupiter and each body gets its own visit" do
    :rand.seed(:exsss, {17, 29, 31})

    for k <- 1..32 do
      initial = Return.admission("D07-0001", 1300, k)
      start = %{entities: %{"dredger-07" => initial}, owners: %{}}

      full =
        Enum.reduce(1..4, start, fn i, state ->
          {:ok, visit, row} = Inbound.plan(state, 1, k)
          assert visit == "D07-000#{i + 1}"
          m = row["motion"]
          assert dot(m["v"], [-0.78, 0.57, -0.275]) >= 0
          assert_in_delta dot(m["q"], m["q"]), 1, 0.000001
          assert_in_delta dot(m["v"], m["v"]), 3025, 0.000001
          [x, y, z, w] = m["q"]
          forward = [2 * (x * y - w * z), 1 - 2 * (x * x + z * z), 2 * (y * z + w * x)]
          assert_in_delta dot(m["v"], forward), 55, 0.000001
          put_in(state, [:entities, row["entity_id"]], row)
        end)

      {:ok, "D07-0006", fifth} = Inbound.plan(full, 1, k)
      assert [arrival] = Inbound.list(%{entities: %{fifth["entity_id"] => fifth}, owners: %{}})
      queue = Inbound.list(full) ++ [arrival]
      assert length(Enum.uniq_by(queue, & &1.slot)) == 5
      assert Enum.any?(queue, &(Enum.at(&1.gate, 1) > 6600))
      assert Return.key(full.entities) == "dredger-07"
      assert Return.survey(full).visit == "D07-0001"
      assert Enum.all?(queue, &(&1.gate == Inbound.gate(&1.slot)))
      assert Enum.all?(Inbound.list(full), &(&1.bp in 1000..2000 and not &1.ready))

      assert {^full, "hold"} =
               Return.report(
                 full,
                 %{
                   "entity_id" => "dredger-07-0002",
                   "at" => 0,
                   "args" => %{"visit" => "D07-0001"},
                   "name" => "through"
                 },
                 :live
               )
    end
  end

  test "parallel, intersecting and stationary tracks" do
    a = [0, 0, 0]
    b = [10000, 0, 0]
    assert Inbound.separated?(a, b, [0, 1000, 0], [10000, 1000, 0])
    refute Inbound.separated?(a, b, [5000, -3000, 0], [5000, 3000, 0])
    refute Inbound.separated?(a, b, [5000, 2, 0], [5000, 2, 0])
    assert Inbound.separated?(a, b, [5000, 0, 500], [5000, 0, 500])
  end

  test "deployed foils need more space than a folded tug near its hold" do
    a = [0, 0, 0]
    b = [0, 61000, 0]
    c = [4000, 0, 0]
    refute Inbound.routes_clear?(a, b, c, [4000, 61000, 0])
    assert Inbound.routes_clear?(a, b, c, [4000, 55000, 0])
    assert Inbound.routes_clear?(a, b, [6000, 0, 0], [6000, 61000, 0])
    refute Inbound.routes_clear?(a, b, [100, 58000, 0], [100, 58000, 0])
  end

  @tag :tmp_dir
  test "twenty independent holds, durable queue order and no slot reuse during transfer", %{
    tmp_dir: dir
  } do
    :rand.seed(:exsss, {313, 411, 6411})

    state =
      Enum.reduce(1..20, %{entities: %{}, owners: %{}}, fn i, state ->
        {:ok, _, row} = Inbound.plan(state, 0, i)
        put_in(state, [:entities, row["entity_id"]], row)
      end)

    waiting = Inbound.list(state)
    assert length(Enum.uniq_by(waiting, & &1.gate)) == 20
    assert Enum.map(waiting, & &1.serial) == Enum.to_list(1..20)

    for a <- waiting, b <- waiting, a.serial < b.serial do
      assert Inbound.routes_clear?(a.gate, a.position, b.gate, b.position)
    end

    path = Path.join(dir, "queue.flight")
    Loom.Flight.save(path, state)
    assert Inbound.list(Loom.Flight.load(path)) == waiting
    [head | rest] = waiting

    merged =
      state
      |> put_in([:entities, head.id, "motion", "p"], head.gate)
      |> update_in([:entities, head.id, "fields", "dispatch"], fn d ->
        hd(String.split(d, "/outer/")) <> "/approach"
      end)

    assert Return.key(merged.entities) == head.id
    assert Inbound.list(merged) == rest
    {:ok, "D07-0021", row} = Inbound.plan(merged, 0, 22)
    [new] = Inbound.list(%{entities: %{row["entity_id"] => row}, owners: %{}})
    assert new.slot != head.slot
  end

  test "crossing a gate at speed never clears a ship and a held visit stays in the queue" do
    state = %{entities: %{}, owners: %{}}
    {:ok, "D07-0009", r} = Inbound.plan(state, 8, 90)
    id = r["entity_id"]

    gate =
      String.split(r["fields"]["dispatch"], "/")
      |> List.last()
      |> String.split(",")
      |> Enum.take(3)
      |> Enum.map(&String.to_integer/1)

    s = put_in(state, [:entities, id], put_in(r, ["motion", "p"], gate))
    assert [%{ready: false}] = Inbound.list(s)

    assert [%{ready: true, physics: false}] =
             Inbound.list(put_in(s, [:entities, id, "motion", "v"], [0, 0, 0]))

    assert Return.key(s.entities) == nil
    assert Inbound.arrives?(0.001)
    refute Inbound.arrives?(0.01)
  end
end
