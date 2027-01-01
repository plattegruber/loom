defmodule Loom.TrussEnduranceTest do
  use ExUnit.Case, async: true

  alias Loom.{
    Argosy,
    BerthRegister,
    Mass,
    QuayRadio,
    RimDrone,
    RimVisit,
    Snapshot,
    TrussBeds,
    Universe,
    Vehicle
  }

  # Controller endurance. The six routes use the same conservative test
  # vector. This exercises custody and fuel accounting, not Unreal physics.
  @tag :tmp_dir
  test "six returning teams share one route through repeated duty and restart", %{tmp_dir: dir} do
    w = %Universe{at: 100, argosy: Argosy.new(100), skiffs: []}

    w =
      Enum.reduce(0..2, w, fn wave, prior ->
        reports =
          for {l, n} <- Enum.with_index(TrussBeds.lanes()) do
            {12 + wave * 6 + n, TrussBeds.bed(l), {List.duplicate(Mass.kg(25), 8), nil}}
          end

        {w, {:accounted, _, _}} = RimVisit.arrivals(prior, reports, prior.at)
        assert map_size(w.rim_drones) == 48
        assert Enum.all?(w.rim_drones, fn {_, d} -> d.duty >= 36 + wave * 6 end)
        path = Path.join(dir, "teams")
        Snapshot.save!(path, w)
        restored = Snapshot.load!(path, w.at)
        assert restored.rim_drones == w.rim_drones
        w = drain(restored, reports, 48)

        for {i, b, _} <- reports do
          ds = Enum.map(TrussBeds.ids(b), &w.rim_drones[&1])

          assert {:locked, _} =
                   RimDrone.dispatch(ds, i + 30, List.duplicate(TrussBeds.allowance(b), 8))
        end

        assert w.relief.visits ==
                 prior_visits(prior) +
                   Enum.count(restored.rim_drones, fn {_, d} -> d.state == :seeking end)

        w
      end)

    assert w.relief.visits > 96
    fuel = Enum.sum(for {_, d} <- w.rim_drones, do: Mass.to_grams(Vehicle.fuel(d.vehicle)))
    spent = Enum.sum(for {_, d} <- w.rim_drones, do: Mass.to_grams(d.vehicle.burned))
    assert spent == 48 * 3 * 25000 + w.relief.visits * 60535
    assert fuel + spent == 6 * Enum.sum(83000..104_000//3000) + Mass.to_grams(w.argosy.delivered)
  end

  defp prior_visits(%{relief: nil}), do: 0
  defp prior_visits(w), do: w.relief.visits

  defp drain(w, reports, left) do
    {w, {:accounted, done, _}} = RimVisit.arrivals(w, Enum.reverse(reports), w.at)

    if length(done) == 6 do
      assert w.relief.active == nil
      w
    else
      assert left > 0
      %{active: id, bed: bed, pitch: i} = w.relief
      assert id in TrussBeds.ids(bed)
      w = report(w, i, bed, id, 3, 18911, [500, -4800, -1300]) |> QuayRadio.advance(w.at + 30)
      assert [%{id: ^id, hangar_id: 2}] = BerthRegister.customers(w)
      w = report(w, i, bed, id, 8, 30780, [5.73, -210.9695, -0.18])
      t = w.relief.pump_at + 60
      w = RimVisit.pump(w, t)
      w = report(%{w | at: t}, i, bed, id, 11, 32000, [100, -210, 61])
      assert [] == BerthRegister.customers(w)
      {x, y, z} = TrussBeds.datum(bed)
      j = rem(id, 10) - 1

      stop = [
        x - 56.36 + if(j < 4, do: -2.675, else: 2.675),
        y - 128_066.585 + if(rem(j, 4) < 2, do: 9, else: -9),
        z - 30259.978 + if(rem(j, 2) == 0, do: -5.5, else: 5.5)
      ]

      w = report(w, i, bed, id, 16, 60535, stop)
      assert w.rim_drones[id].state == :ready
      drain(w, reports, left - 1)
    end
  end

  defp report(w, i, bed, id, leg, burn, pos) do
    r = %{id: id, leg: leg, burn: burn, pos: pos, speed: 0, tip: 0, door: 1000}
    {w, _} = RimVisit.step(w, {i, bed}, {List.duplicate(Mass.kg(25), 8), r}, w.at)
    w
  end
end
