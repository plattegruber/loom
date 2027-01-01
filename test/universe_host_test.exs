defmodule Loom.UniverseHostTest do
  use ExUnit.Case, async: true
  alias Loom.{Flight, RingHost, RingLine, OldTown, UniverseHost}
  @moduletag :tmp_dir

  test "one global position for each actor, including after a second boot", %{tmp_dir: dir} do
    base = Path.join(dir, "watch.flight")
    old = Path.join(dir, "watch.ring.flight")
    ship = %{"motion" => %{"p" => [1, 2, 3]}}
    Flight.save(base, %{entities: %{"skiff-01" => ship}, rev: 73, world: "argosy"})
    legacy = RingHost.load({old, :workfront})
    legacy = put_in(legacy, [:entities, RingHost.id(), "motion", "p"], [81.5, -3, 6])
    Flight.save(old, Map.merge(legacy, %{world: "ring-eight", grants: %{expired: 1}}))
    merged = UniverseHost.load(base)
    assert merged.entities["skiff-01"] == ship
    assert merged.entities[RingHost.id()]["motion"]["p"] == [81.5, -25003, 6]
    assert merged.entities[RingLine.id()]["motion"]["p"] == [0, -25000, 0]
    assert merged.entities[OldTown.id()]["motion"]["p"] |> Enum.at(1) == -24628

    assert UniverseHost.local(merged).entities[RingHost.id()]["motion"] ==
             legacy.entities[RingHost.id()]["motion"]

    refute Map.has_key?(merged, :grants)
    changed = put_in(merged, [:entities, RingHost.id(), "motion", "p"], [80, -25001, 4])
    UniverseHost.save(base, changed)
    assert UniverseHost.load(base) == changed
    assert Flight.load(old).entities == legacy.entities
    Flight.save(base, update_in(merged.entities, &Map.delete(&1, OldTown.id())))
    assert_raise RuntimeError, ~r/Partial Ashgrove/, fn -> UniverseHost.load(base) end
  end

  test "the global frame cannot cause a spurious receipt" do
    id = RingHost.id()
    d = %{entities: Map.new(UniverseHost.ring_ids(), &{&1, RingHost.initial(0)}), grants: %{}}
    message = %{"name" => "secured", "entity_id" => id, "args" => %{"visit" => "none"}, "at" => 0}
    assert {^d, "hold"} = UniverseHost.report(d, message, :live)
  end
end
