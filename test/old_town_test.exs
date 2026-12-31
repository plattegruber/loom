defmodule Loom.OldTownTest do
  use ExUnit.Case, async: true
  alias Loom.{OldTown, RingLine}

  defp state do
    pad = "/12000000/0/26000"

    pack = %{
      "motion" => %{
        "p" => OldTown.seat(),
        "q" => OldTown.rotation(),
        "v" => [0, 0, 0],
        "w" => [0, 0, 0]
      },
      "fields" => %{"order" => OldTown.visit(), "progress" => "11/0" <> String.duplicate(pad, 8)}
    }

    %{at: 100_000, owners: %{OldTown.id() => :physics}, entities: %{OldTown.id() => pack}}
  end

  test "each product has a dedicated home and both sides of the bridge come from one shop" do
    assert Enum.uniq(OldTown.sites()) == OldTown.sites()
    assert length(OldTown.sites()) == 16
    assert OldTown.factory(2) == OldTown.factory(3)
    assert OldTown.factory(5) == "OT_pack"
    assert OldTown.factory(6) == OldTown.factory(4)
    assert Enum.all?(16..45, &(OldTown.factory(&1) == "OT_cowl"))
    assert OldTown.factory(0) == nil
    assert OldTown.queues(RingLine.initial())["OT_pack"] == [{-7, 5}, {-6, 5}]
  end

  test "reserve only the surveyed saddle and preserve the other magnet queue" do
    l = RingLine.initial()
    s = put_in(state(), [:entities, OldTown.id(), "fields", "order"], "waiting")
    assert {^l, %{dispatch: true}} = OldTown.observe(l, s, false)
    assert {^l, %{dispatch: false}} = OldTown.observe(l, %{s | owners: %{}}, false)
    refute elem(OldTown.observe(put_in(l.steps[-7], 4), s, false), 1).dispatch
  end

  test "only the authorised magnet after withdrawal, both jaws and all pins can advance bay 17" do
    l = RingLine.initial()
    s = state()
    m = [:entities, OldTown.id(), "motion"]
    p = [:entities, OldTown.id(), "fields", "progress"]

    for bad <- [
          %{s | owners: %{}},
          put_in(s, m ++ ["p"], OldTown.dock()),
          put_in(s, m ++ ["v"], [0, 0.2, 0]),
          put_in(s, m ++ ["q"], [0, 0, 0, 1]),
          put_in(s, p, "11/0"),
          put_in(s, p, "ready"),
          update_in(s, p, &String.replace_prefix(&1, "11/", "10/")),
          update_in(s, p, &String.replace_prefix(&1, "11/0/12000000", "11/0/10000000")),
          put_in(s, [:entities, OldTown.id(), "fields", "order"], "OT_pack/18/001")
        ] do
      assert {^l, _} = OldTown.observe(l, bad, false)
    end

    {accepted, _} = OldTown.observe(l, s, false)
    assert accepted.steps[-7] == 7
    assert accepted.steps[-6] == 5
    assert OldTown.queues(accepted)["OT_pack"] == [{-6, 5}]
    assert accepted.receipts == %{{-7, 5} => 100, {-7, 6} => 100}
    assert {^accepted, _} = OldTown.observe(accepted, %{s | at: 999_999}, false)
    assert {cleared, _} = OldTown.observe(accepted, s, true)
    assert cleared.steps[1] == 0
  end
end
