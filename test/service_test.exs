defmodule Loom.ServiceTest do
  use ExUnit.Case, async: true
  alias Loom.{Argosy, BerthRegister, Flight, Return, Service, Snapshot}
  @visit "D07-0001"

  defp station do
    w = Argosy.new(0)

    %{
      w
      | stern: %{"visit" => @visit, "phase" => "clear"},
        raw_ice: %{"ICE-0001" => %{"state" => "raw"}},
        skiffs:
          Enum.map(
            w.skiffs,
            &%{
              &1
              | phase: :on_route,
                due_at: nil,
                hangar_id: nil,
                requested_at: nil,
                fuel_kg: 200
            }
          )
    }
  end

  defp pose(step) do
    q = :math.sqrt(0.5)
    start = step == "request"

    %{
      "p" => Service.destination(if(start, do: "waiting", else: step)),
      "v" => [0, 0, 0],
      "w" => [0, 0, 0],
      "q" => if(start, do: [0, 0, 1, 0], else: [0, 0, q, q])
    }
  end

  defp go(w, name, at) do
    {:ok, next} = Service.confirm(w, @visit, name, pose(name), at)
    next
  end

  defp step(w), do: Service.get(w)["step"]
  defp promised(w), do: w |> BerthRegister.customers() |> BerthRegister.promised_kg()

  defp dock,
    do: station() |> go("request", 1) |> go("outside", 2) |> go("gallery", 3) |> go("descend", 4)

  test "H03 is exclusive, other lanes can serve compatible ships, and clearance wakes the tug" do
    w = station()
    skiff = %{hd(w.skiffs) | phase: :departing, hangar_id: 3, requested_at: 0}
    w = Argosy.replace(w, skiff) |> go("request", 1)
    assert step(w) == "waiting"
    assert promised(w) == 0
    other = %{Enum.at(w.skiffs, 1) | phase: :waiting, requested_at: 2, fuel_kg: 80}
    w = w |> Argosy.replace(other) |> Argosy.assign_hangars()
    assert Enum.at(w.skiffs, 1).hangar_id == 1
    {:ok, w} = Flight.settle(w, Flight.visit(skiff), "lane_clear", 3)
    assert step(w) == "outside"
    assert promised(w) == 12120
    assert Enum.count(BerthRegister.customers(w), &(&1.hangar_id == 3)) == 1
  end

  test "a short tank waits without claiming a bay or processing ice" do
    w = station() |> put_in([Access.key(:tank), Access.key(:fuel_kg)], 11999) |> go("request", 1)
    assert step(w) == "waiting"
    assert hd(Service.customer(w)).hangar_id == nil
    assert w == Flight.advance(w, 999)
    {:ok, w} = Argosy.receive_batch(w, 1, 1, 1000)
    assert step(w) == "outside" and promised(w) == 12000
    assert w.raw_ice == station().raw_ice
  end

  test "no contact with a stale visit, wrong gate, moving, off-axis or rotating tug" do
    w = dock()
    p = pose("approach")
    assert :hold == Service.confirm(w, "old", "approach", p, 5)
    assert :hold == Service.confirm(w, @visit, "disconnect", p, 5)

    for bad <- [
          %{p | "p" => [2.42, -415.9795, 0]},
          %{p | "v" => [0.01, 0, 0]},
          %{p | "w" => [0, 0, 0.01]},
          %{p | "q" => [0, 0, 1, 0]}
        ] do
      assert :hold == Service.confirm(w, @visit, "approach", bad, 5)
    end

    assert Flight.advance(w, 999).tank == w.tank
  end

  @tag :tmp_dir
  test "restart while pumping, exact debit, valve shut and physical egress before release", %{
    tmp_dir: dir
  } do
    w = dock() |> go("approach", 10) |> Flight.advance(13)
    assert w.tank.fuel_kg == 47880 and promised(w) == 11880
    assert :hold == Service.confirm(w, @visit, "approach", pose("approach"), 14)
    p = Path.join(dir, "shift.json")
    Snapshot.save!(p, w)
    w = Snapshot.load!(p, 310) |> Flight.advance(310)
    assert step(w) == "disconnect"
    assert w.tank.fuel_kg == 36000 and w.delivered_kg == 12000
    assert Flight.advance(w, 999) == w
    assert w.raw_ice == station().raw_ice
    w = w |> go("disconnect", 311) |> go("withdraw", 312)
    assert hd(Service.customer(w)).hangar_id == 3
    w = go(w, "rise", 313)
    assert hd(Service.customer(w)).hangar_id == nil
    assert step(go(w, "outbound", 314)) == "ready"
    assert Service.suffix(w) == "/outbound/12000000"
  end

  test "clock and duplicate reads cannot apply the same fuel twice" do
    r = Return.initial(0, 1641, "SplitKeel")

    r =
      put_in(r, ["fields"], %{
        "dispatch" => "D07-0001/SplitKeel/ICE-0001/8205/Stern/1050/clear/42/fueling/3500000",
        "meter" => 4000.0,
        "fragment" => "0,0,0,0,0,0,0,0,0,1,0,0,0"
      })

    d = %{entities: %{"dredger-07" => r}, owners: %{"dredger-07" => :physics}}

    for _ <- 1..3 do
      assert %{fuel: 7705.0, mass: 57705.0, received: 3500.0, ice: %{accepted_at: 42}} =
               Return.survey(d)
    end
  end
end
