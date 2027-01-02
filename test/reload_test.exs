defmodule Loom.ReloadTest do
  use ExUnit.Case, async: true
  alias Loom.{ActorLog, FuelTank, Mass, MobileService, Snapshot, Tanker, Universe, Vehicle}

  defp report(w, fields, t), do: MobileService.observe(w, "B2;L1;J," <> fields, t)
  defp pump(w, s), do: report(w, "1,1,8,0,0,360560,1,29650,0,1,#{s}", 120 + s)

  defp inbound do
    w = %{Universe.new(100) | skiffs: []} |> MobileService.observe("B2")

    w =
      update_in(w.tankers[1], fn s ->
        Tanker.release(%{s | cargo: FuelTank.debit(s.cargo, s.cargo.remaining)})
      end)

    w |> report("1,1,4,0,0,324098,0", 100) |> MobileService.observe("B2;L1", 119)
  end

  @tag :tmp_dir
  test "contact, one meter across restart, clear before reuse and preserve the lifetime burn", %{
    tmp_dir: dir
  } do
    path = Path.join(dir, "shift")
    a = inbound()
    assert a.tankers[1].mode == :approaching
    b = pump(a, 0)
    assert b.tankers[1].mode == :loading
    c = pump(b, 180)
    assert Vehicle.fuel(c.tankers[1].vehicle) == Mass.grams(3_999_440)
    assert c.tankers[1].cargo.remaining == Mass.grams(0)
    assert c.argosy.delivered == Mass.grams(360_000)
    Snapshot.save!(path, c)
    r = Snapshot.load!(path, 300)
    assert r.tankers == c.tankers
    assert pump(r, 180) == r
    assert pump(r, 60) == r
    d = pump(r, 1200)
    assert d.tankers[1].mode == :departing
    assert d.argosy.delivered == Mass.grams(2_360_560)
    assert Vehicle.fuel(d.tankers[1].vehicle) == Mass.kg(4000)
    assert d.tankers[1].cargo.remaining == Mass.kg(2000)
    assert pump(d, 1210) == d
    assert d.tanker_clearance.orders[1]
    e = report(d, "1,1,12,0,0,396119,0", 1340)
    assert e.tanker_clearance.orders == %{}
    f = report(e, "1,1,17,0,0,739605,0", 5000)
    assert %{mode: :parked, cycle: 2} = f.tankers[1]
    assert f.tankers[1].vehicle.burned == Mass.grams(739_605)
    assert Tanker.order(f.tankers[1]) == "K,1,2,parked,2000000,3620955,0"
    assert pump(f, 1300) == f

    for {x, y} <- [{a, b}, {b, c}, {r, d}, {d, e}, {e, f}], do: ActorLog.record(path, x, y)
    rows = File.stream!(ActorLog.path(path)) |> Enum.map(&Jason.decode!/1)
    assert Enum.all?(rows, &(&1["actor_id"] && &1["recorded_at"]))
    paid = Enum.filter(rows, &(&1["event"] == "transfer"))
    assert Enum.map(paid, & &1["amount_g"]) == [360_000, 2_000_560]
    assert Enum.all?(paid, &(&1["actor_id"] == "argosy" and &1["peer_id"] == "tanker-1"))
  end

  test "bad physical evidence cannot start or advance the pump" do
    for w <- [inbound(), pump(inbound(), 0)],
        fields <- [
          "2,1,8,0,0,360560,1,29650,0,1",
          "1,2,8,0,0,360560,1,29650,0,1",
          "1,1,8,1,0,360560,1,29650,0,1",
          "1,1,8,0,1,360560,1,29650,0,1",
          "1,1,8,0,0,360560,0,29650,0,1",
          "1,1,8,0,0,360560,1,29500,0,1",
          "1,1,8,0,0,360560,1,29650,19,1",
          "1,1,8,0,0,360560,1,29650,0,0"
        ] do
      for s <- [0, 120] do
        next = report(w, fields <> ",#{s}", 300)
        assert next.tankers[1].mode == w.tankers[1].mode
        assert next.argosy == w.argosy
      end
    end
  end
end
