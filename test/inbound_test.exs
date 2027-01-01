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

      assert Inbound.plan(full, 1, k) == :full
      assert Return.key(full.entities) == "dredger-07"
      assert Return.survey(full).visit == "D07-0001"
      assert Enum.map(Inbound.list(full), & &1.slot) |> Enum.sort() == [0, 1, 2, 3]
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
