defmodule Loom.MaintenanceTest do
  use ExUnit.Case, async: true
  alias Loom.{Argosy, BerthRegister, Flight, Maintenance, Snapshot}
  @moduletag :tmp_dir

  defp base do
    w = Loom.Universe.new(0)

    skiffs =
      Enum.map(
        w.skiffs,
        &Loom.Skiff.with_fuel(%{&1 | activity: %Loom.MailRun{}}, Loom.Mass.kg(200))
      )

    Maintenance.install(%{w | skiffs: skiffs})
  end

  test "closing the test rack frees the bays without erasing fuel history or accepting late work" do
    w = base()
    k = "welder-01"
    old = w.maintenance[k]
    busy = Maintenance.assign(w, k)
    assert Maintenance.customers(busy) != []
    closed = Maintenance.decommission(busy)
    assert Maintenance.customers(closed) == []
    assert closed.maintenance[k]["vehicle"] == old["vehicle"]
    assert closed.argosy == busy.argosy
    assert closed == Maintenance.decommission(closed)
    assert closed == Maintenance.advance(closed, 10_000)
    assert :hold == Maintenance.confirm(closed, k, Maintenance.tag(old), motion(old), 10_001)
  end

  defp motion(a), do: Map.put(Maintenance.initial(a, 0)["motion"], "p", Maintenance.goal(a))

  defp arrive(w, k, t) do
    a = w.maintenance[k]

    w =
      if a["step"] == "engage" and Maintenance.bay(k) == 2 and
           a["main_g"] == (a["signed_main_g"] || 0) do
        report(
          w,
          k,
          (Loom.Mass.to_grams(a["vehicle"].burned) + 1561) / 1000,
          (a["main_g"] + 1561) / 1000
        )
      else
        w
      end

    {:ok, next} = Maintenance.confirm(w, k, Maintenance.tag(a), motion(a), t)
    next
  end

  defp report(w, k, total, main) do
    Maintenance.meter(w, %{k => %{"fields" => %{"meter" => total, "main" => main}}})
  end

  test "burn is cumulative, repeated receipts and bad poses cannot complete work" do
    k = "dt-01"
    w = base() |> report(k, 3.7, 1.5)
    assert report(w, k, 3.7, 1.5) == w
    assert report(w, k, 3.6, 1.2) == w
    a = w.maintenance[k]
    assert a["main_g"] == 1500
    assert Loom.Mass.to_grams(a["vehicle"].tank.remaining) == 32300
    tag = Maintenance.tag(a)

    for {field, val} <- [{"p", [0, 0, 0]}, {"v", [1, 0, 0]}, {"q", [0, 0, 1, 0]}] do
      assert :hold == Maintenance.confirm(w, k, tag, Map.put(motion(a), field, val), 24)
    end

    w = arrive(w, k, 25)
    assert :hold == Maintenance.confirm(w, k, tag, motion(a), 26)
    assert w.maintenance[k]["jobs"] == 1
  end

  test "a pad requires its own main burn and retains a bounded receipt" do
    k = "dt-02"
    w = base()
    a = w.maintenance[k]
    assert :hold == Maintenance.confirm(w, k, Maintenance.tag(a), motion(a), 3)
    w = w |> arrive(k, 25) |> arrive(k, 40) |> Maintenance.advance(335) |> arrive(k, 340)
    a = w.maintenance[k]
    assert a["step"] == "engage"
    assert :hold == Maintenance.confirm(w, k, Maintenance.tag(a), motion(a), 365)
    done = arrive(w, k, 370).maintenance[k]
    assert done["last"]["main_g"] == 1561
    assert map_size(done["fixtures"]) == 2
  end

  test "an occupied H02 holds a single drone and its peers keep working" do
    w = base()
    ship = %{hd(w.skiffs) | activity: Loom.Refueling.request(1) |> Loom.Refueling.reserve(2)}
    k = "dt-01"
    w = w |> Loom.Universe.replace(ship) |> arrive(k, 24) |> arrive(k, 40)
    assert w.maintenance[k]["step"] == "waiting"
    w = w |> report("dt-02", 70, 2) |> arrive("dt-02", 41) |> arrive("dt-02", 66)
    assert Maintenance.member?(w.maintenance["dt-02"])
    assert w.maintenance["dt-02"]["jobs"] == 1
    held = Maintenance.advance(w, 365)
    assert held.maintenance["dt-02"]["step"] == "rest"
    assert held.maintenance["dt-02"]["holding"] == Maintenance.goal(held.maintenance["dt-02"])

    w =
      w
      |> Loom.Universe.replace(%{ship | activity: %Loom.MailRun{}})
      |> Argosy.assign_hangars()

    assert w.maintenance[k]["step"] == "gallery"
    assert BerthRegister.promised_kg(BerthRegister.customers(w)) == 110
    assert Enum.count(w.maintenance, fn {_, a} -> Maintenance.member?(a) end) == 2
    w = w |> arrive(k, 80) |> arrive(k, 95) |> arrive(k, 130) |> Maintenance.advance(185)
    w = w |> arrive(k, 220) |> arrive(k, 260) |> arrive(k, 320)
    assert w.maintenance[k]["step"] == "returning"
    assert w.maintenance["dt-02"]["step"] == "rest"
    w = arrive(w, k, 350)
    assert w.maintenance["dt-02"]["step"] == "gallery"
    assert w.maintenance[k]["step"] == "engage"
  end

  test "the Welder waits for stock then keeps its job across a mid-pump restart", %{tmp_dir: dir} do
    k = "welder-01"
    w = base()
    w = put_in(w.argosy.tank, Loom.Tank.new(2000))
    w = w |> report(k, 400, 0) |> arrive(k, 30) |> arrive(k, 62)
    assert w.maintenance[k]["step"] == "waiting"
    w = put_in(w.argosy.tank, Loom.Tank.new(8000)) |> Argosy.assign_hangars()
    assert w.maintenance[k]["step"] == "gallery"
    assert Maintenance.job(w.maintenance[k]) == "Weld seam B"
    w = w |> arrive(k, 120) |> arrive(k, 160)
    assert Flight.advance(w, 5000).maintenance[k]["step"] == "dock"
    w = w |> arrive(k, 250) |> Flight.advance(260)
    assert Loom.Tank.stock_kg(w.argosy.tank) == 7600
    path = Path.join(dir, "maintenance.json")
    Snapshot.save!(path, w)
    back = Snapshot.load!(path, 261) |> Flight.advance(450)
    assert Loom.Mass.to_grams(back.maintenance[k]["vehicle"].tank.remaining) == 6_000_000
    assert Loom.Tank.stock_kg(back.argosy.tank) == 4010
    assert Flight.advance(back, 570).argosy.tank == back.argosy.tank
    assert hd(Maintenance.customers(back)).hangar_id == 1
    w = back |> arrive(k, 610) |> arrive(k, 660) |> arrive(k, 700)
    assert Maintenance.customers(w) == []
    assert w.maintenance[k]["visits"] == 1
    assert Maintenance.job(w.maintenance[k]) == "Weld seam B"
    w = w |> arrive(k, 730) |> arrive(k, 800)
    assert w.maintenance[k]["last"]["job"] == "Weld seam B"
    assert w.maintenance[k]["jobs"] == 2
    assert Maintenance.install(w) == w
  end
end
