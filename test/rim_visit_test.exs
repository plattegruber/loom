defmodule Loom.RimVisitTest do
  use ExUnit.Case, async: true

  alias Loom.{
    Argosy,
    BerthRegister,
    Mass,
    Propellant,
    QuayRadio,
    RimVisit,
    Snapshot,
    Tank,
    Universe,
    Vehicle
  }

  defp start do
    w = %Universe{at: 100, argosy: Argosy.new(100), skiffs: []}
    {w, "V,3,8111,seeking,60000"} = RimVisit.step(w, 3, {:handover, nil}, 100)
    w
  end

  defp observe(w, leg, burn, pos, opts \\ []) do
    r = %{
      id: 8111,
      leg: leg,
      burn: burn,
      pos: pos,
      speed: Keyword.get(opts, :speed, 0),
      door: Keyword.get(opts, :door, 1000),
      tip: Keyword.get(opts, :tip, 3)
    }

    {w, _} = RimVisit.step(w, 3, {:handover, r}, w.at)
    w
  end

  @tag :tmp_dir
  test "release, timed H02 radio, physical connection, stock conservation, interruption and return",
       %{tmp_dir: dir} do
    w = start()
    assert Enum.count(w.rim_drones, fn {_, d} -> d.state == :ready end) == 6
    assert BerthRegister.promised_kg(BerthRegister.customers(w)) == 0
    assert observe(w, 3, 0, [100_000, 0, 0]).rim_drones[8111].state == :calling
    w = observe(w, 3, 23000, [500, -4800, -1300]) |> QuayRadio.advance(125)
    assert w.rim_drones[8111].state == :approaching
    assert w == observe(w, 8, 22000, [5.73, -210.9695, -0.18])
    seat = [5.73, -210.9695, -0.18]
    w = observe(w, 8, 30000, seat, tip: 12)
    assert w == observe(w, 8, 30000, seat, door: 999)
    assert w == observe(w, 8, 30000, seat, speed: 3)
    assert w == observe(w, 8, 30000, [5.8, -210.9695, -0.18])
    assert w.relief.pump_at == nil
    w = observe(w, 8, 30000, seat)
    t = w.relief.pump_at
    partial = RimVisit.pump(w, t + 9)
    assert partial.rim_drones[8111].state == :fueling
    assert Vehicle.fuel(partial.rim_drones[8111].vehicle) == Mass.kg(48)
    path = Path.join(dir, "watch.json")
    Snapshot.save!(path, partial)
    w = Snapshot.load!(path, t + 9)
    assert w.rim_drones == partial.rim_drones
    assert w.relief == partial.relief
    assert w == RimVisit.pump(w, t + 9)
    w = RimVisit.pump(w, t + 40)
    assert w.rim_drones[8111].state == :departing
    assert Tank.stock_kg(w.argosy.tank) == 47920
    assert w.argosy.delivered == Mass.kg(80)
    assert w == RimVisit.pump(w, t + 80)
    assert w == observe(w, 9, 30000, [35.72, -210.9695, -0.18])
    assert [%{hangar_id: 2}] = BerthRegister.customers(w)
    assert w == observe(w, 10, 30000, [100, -210.9695, 59])
    w = observe(w, 11, 30011, [100, -210.9695, 61])
    assert [] == BerthRegister.customers(w)
    [x, y, z] = home = RimVisit.home_seat(3, 8111)
    assert w == observe(w, 16, 30011, [x, y - 4, z])
    assert w == observe(w, 16, 30011, RimVisit.home_seat(3, 8112))
    w = observe(w, 16, 62000, home)
    assert w.relief.visits == 1
    refute Map.has_key?(w.air.links, 8111)
    refute 8111 in Map.get(w.air.links, 0, [])
    assert w.rim_drones[8111].state == :ready
    assert Vehicle.fuel(w.rim_drones[8111].vehicle) == Mass.kg(78)
    assert w.relief.active == 8112
    assert w == observe(w, 16, 62000, [-3030, -126_316.59, -30173.978])
    assert w == Propellant.advance(w, w.at)
  end

  test "a member's reported burn is debited only once on an accepted home stop" do
    packet =
      RimVisit.evidence(
        "F2|+1,3,-1,14,0,0,160000;M,3,20000,20000,20000,20000,20000,20000,20000,20000",
        3
      )

    w = %Universe{at: 30, argosy: Argosy.new(30), skiffs: []}
    {w, tag} = RimVisit.step(w, 3, packet, 30)
    assert tag == "V,3,8111,seeking,63000"
    assert {w, tag} == RimVisit.step(w, 3, packet, 35)
    assert nil == RimVisit.evidence("F2|+1,3,-1,14,0,0,160000;M,3,4,14", 3)
  end

  test "a low eighth crew member holds only the truss until back in its own seat" do
    w = %Universe{at: 50, argosy: Argosy.new(50), skiffs: []}
    # A measured duty with one high reading. Replaying the packet cannot double debit it.
    loads = Enum.map([1, 1, 1, 1, 1, 1, 1, 36], &Mass.kg/1)
    {w, v} = RimVisit.step(w, -23, {loads, nil}, 50)
    assert v == "V,-23,8118,seeking,68000"
    assert {w, v} == RimVisit.step(w, -23, {loads, nil}, 51)

    line = %{
      first: -23,
      steps: Map.new(-23..1, &{&1, -1}) |> Map.put(-23, 0),
      runs: %{1 => {-23, -1}},
      receipts: %{{-23, -1} => 20}
    }

    id = Loom.RingLine.id()

    status = fn l ->
      %{
        at: 50_000,
        owners: %{id => :physics},
        entities: %{
          id => %{
            "fields" => %{
              "order" => Loom.RingProduction.order(l),
              "progress" => "F2|+1,-23,-1,14,0,0,43000"
            }
          }
        }
      }
    end

    {held, _} = Loom.RingProduction.observe(line, status.(line), v)
    assert held.runs[1] == {-23, -1}
    assert map_size(held.runs) > 1
    {next, _} = Loom.RingProduction.observe(held, status.(held), nil)
    assert next.runs[1] == {-22, -1}
    refute Map.has_key?(next, :visit)
  end
end
