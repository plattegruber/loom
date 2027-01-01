defmodule Loom.RimDroneTest do
  use ExUnit.Case, async: true

  alias Loom.{
    Argosy,
    BerthRegister,
    Mass,
    Radio,
    RimDrone,
    QuayRadio,
    Snapshot,
    Universe,
    Vehicle
  }

  defp trial() do
    [_head | rows] =
      File.read!(Path.join(__DIR__, "fixtures/ashgrove_truss.csv"))
      |> String.split("\n", trim: true)

    for row <- rows do
      [1, 12, -1, phase, 1, team | shoes] =
        row |> String.trim() |> String.split(",") |> Enum.map(&String.to_integer/1)

      assert length(shoes) == 8
      assert abs(team - Enum.sum(shoes)) <= 4
      {phase, Enum.map(shoes, &Mass.grams/1)}
    end
  end

  @tag :tmp_dir
  test "meter all eight real JetSelect outputs, restore during lock and refuse a second unaffordable lift",
       %{tmp_dir: dir} do
    path = Path.join(dir, "watch")
    [{9, loaded}, {14, back}] = trial()

    drones =
      Map.new(1..8, fn shoe ->
        {:ok, d} = RimDrone.attach(RimDrone.new(1, shoe, Mass.kg(110)), 1)
        d = RimDrone.observe(d, 1, :installed, Enum.at(loaded, shoe - 1))
        assert d.state == :locked
        assert RimDrone.observe(d, 2, :home, Mass.kg(107)) == d
        assert RimDrone.observe(d, 1, :home, Mass.kg(1)) == d
        {d.id, d}
      end)

    w = %{Universe.new(100) | rim_drones: drones}
    Snapshot.save!(path, w)
    restored = Snapshot.load!(path, 200)
    assert restored.rim_drones == drones

    for {id, d} <- restored.rim_drones do
      total = Enum.at(back, id - 8111)
      d = RimDrone.observe(d, 1, :home, total)
      assert RimDrone.observe(d, 1, :home, total) == d
      assert Vehicle.fuel(d.vehicle) == Mass.subtract(Mass.kg(110), total)
      assert :infeasible == RimDrone.consider(d, Mass.kg(71))
      {:ok, low} = RimDrone.consider(d, total)
      assert low.state == :seeking
      assert :unavailable == RimDrone.attach(low, 2)
      assert low == RimDrone.restore(id, Jason.decode!(Jason.encode!(RimDrone.encode(low))))
    end
  end

  test "only the member short of the next duty breaks away and the others stay available" do
    [{9, _}, {14, budget}] = trial()
    team = for i <- 1..8, do: RimDrone.new(1, i, Mass.kg(if(i == 3, do: 85, else: 110)))
    assert {:held, roster} = RimDrone.dispatch(team, 2, budget)
    assert [8113] == for(d <- roster, d.state == :seeking, do: d.id)
    assert Enum.count(roster, &(&1.state == :ready)) == 7
    assert :unavailable == RimDrone.dispatch(roster, 2, budget)
    assert :unavailable == RimDrone.dispatch(tl(team), 2, budget)
    assert :unavailable == RimDrone.dispatch(List.duplicate(hd(team), 8), 2, budget)
    assert :infeasible == RimDrone.dispatch(team, 2, List.duplicate(Mass.kg(85), 8))
    fresh = for i <- 1..8, do: RimDrone.new(1, i, Mass.kg(110))
    assert {:locked, cohort} = RimDrone.dispatch(fresh, 2, budget)
    assert Enum.all?(cohort, &(&1.state == :locked))
  end

  test "low fuel cannot tear a team apart under load" do
    {:ok, d} = RimDrone.attach(RimDrone.new(1, 1, Mass.kg(81)), 8)
    d = RimDrone.observe(d, 8, :installed, Mass.kg(44))
    assert d.state == :locked
    assert :unavailable == RimDrone.consider(d, Mass.kg(4))
    assert RimDrone.observe(d, 8, :home, Mass.kg(51)).state == :seeking
  end

  test "a skiff holds H02 until physical clearance even if H01 is free" do
    d = RimDrone.new(1, 1, Mass.kg(38))
    s = %{Loom.Skiff.new(1) | activity: Loom.Refueling.reserve(Loom.Refueling.request(95), 2)}
    air = Radio.survey(%Radio{}, %{0 => [0, 0, 0], d.id => [10, 0, 0], 1 => [0, 1, 0]})

    w = %Universe{
      at: 100,
      argosy: Argosy.new(100),
      skiffs: [s],
      rim_drones: %{d.id => d},
      air: air
    }

    waiting = w |> QuayRadio.hail_drones() |> QuayRadio.advance(140)
    assert waiting.rim_drones[d.id].state == :calling
    assert Enum.any?(waiting.air.history, &(&1.kind == :stand_by))
    assert Radio.commitment(waiting.air, d.id) == nil
    cleared = Argosy.assign_hangars(%{waiting | skiffs: [], at: 145})
    assert Radio.commitment(cleared.air, d.id) == {:held, 2}
  end

  @tag :tmp_dir
  test "out of range, two applicants, a held arm, restart during clearance and a single readback",
       %{tmp_dir: dir} do
    a = RimDrone.new(1, 1, Mass.kg(40))
    b = RimDrone.new(1, 2, Mass.kg(32))

    w = %Universe{
      at: 100,
      argosy: Argosy.new(100),
      skiffs: [],
      rim_drones: %{a.id => a, b.id => b}
    }

    assert QuayRadio.hail_drones(w) == w
    coords = %{0 => [0, 0, 0], a.id => [10001, 0, 0], b.id => [11000, 0, 0]}
    w = %{w | air: Radio.survey(w.air, coords)}
    assert QuayRadio.hail_drones(w) == w
    coords = %{coords | a.id => [9999, 0, 0], b.id => [9900, 0, 0]}
    w = QuayRadio.hail_drones(%{w | air: Radio.survey(w.air, coords)})
    assert QuayRadio.hail_drones(w) == w
    assert length(w.air.pending) == 2
    assert BerthRegister.promised_kg(BerthRegister.customers(w)) == 0
    t = hd(w.air.pending).finish
    assert QuayRadio.advance(w, t - 1) == w
    held = QuayRadio.advance(w, t)
    assert Radio.commitment(held.air, a.id) == {:held, 2}
    assert held.rim_drones[a.id].state == :calling
    assert BerthRegister.promised_kg(BerthRegister.customers(held)) == 110
    path = Path.join(dir, "watch")
    Snapshot.save!(path, held)
    w = Snapshot.load!(path, t) |> QuayRadio.advance(t + 30) |> Argosy.assign_hangars()
    assert w.rim_drones[a.id].state == :approaching
    assert w.rim_drones[b.id].state == :calling
    assert [%{id: id}] = BerthRegister.queue(BerthRegister.customers(w))
    assert id == b.id
    assert w.argosy.delivered == Mass.grams(0)
    assert Enum.count(w.air.history, &(&1.kind == :readback)) == 1
  end
end
