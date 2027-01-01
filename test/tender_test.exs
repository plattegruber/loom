defmodule Loom.TenderTest do
  use ExUnit.Case, async: true
  alias Loom.{Argosy, Mass, Propellant, RimDrone, Tank, Tender, Universe, Vehicle}

  defp crew(team, fuel) do
    for i <- 1..8, into: %{} do
      d = RimDrone.new(team, i, Mass.kg(fuel))
      {d.id, %{d | duty: 5}}
    end
  end

  defp estimate(roster, kg, policy, away \\ nil) do
    Tender.quote(roster, away, Mass.kg(kg), Propellant.pump(), policy)
  end

  test "whole crews compete for cargo, with gram precision and time per connection" do
    roster = Map.merge(crew(3, 39), crew(7, 39))
    assert %{eligible: 2, stops: []} = estimate(roster, 199.999, :next_duty)
    plan = estimate(roster, 479.999, :next_duty)
    assert [%{bed: :magnet, pilots: pilots}] = plan.stops
    assert pilots == for(id <- 8171..8178, do: {id, Mass.kg(25)})
    assert plan.amount == Mass.kg(200)
    assert plan.seconds == 8 * 13

    both = estimate(roster, 480, :next_duty)
    assert Enum.map(both.stops, & &1.bed) == [:magnet, 14]
    assert both.amount == Mass.kg(480)
    assert both.seconds == 8 * (13 + 18)
    assert both.pilots == 16

    assert %{eligible: 2, stops: []} = estimate(roster, 480, :full)
    assert estimate(roster, 1136, :full).amount == Mass.kg(1136)
  end

  test "a crew in the H02 rotation cannot be counted even before its first radio call" do
    roster = crew(1, 39)
    assert estimate(roster, 2000, :full, 8111).eligible == 0

    for blocked <- [
          Map.delete(roster, 8112),
          put_in(roster[8112].duty, 4),
          put_in(roster[8112].state, :returning),
          put_in(roster[8112].state, :locked),
          put_in(roster[8112].state, :ready),
          crew(1, 110),
          %{}
        ] do
      assert estimate(blocked, 2000, :full).eligible == 0
    end
  end

  test "the proposed fill releases the crew through dispatch and does not touch its neighbors" do
    roster = crew(2, 110)
    d = RimDrone.new(2, 4, Mass.kg(63.999))
    {:ok, low} = RimDrone.consider(%{d | duty: 5}, Mass.kg(30))
    roster = Map.put(roster, d.id, low)
    plan = estimate(roster, 6.001, :next_duty)
    assert [%{bed: 16, pilots: [{8124, amount}]}] = plan.stops
    assert amount == Mass.grams(6001)
    assert plan.seconds == 4
    assert estimate(roster, 1000, :full).amount == Mass.grams(46001)
    assert Vehicle.fuel(roster[8124].vehicle) == Mass.grams(63999)
    assert roster[8124].state == :seeking
  end

  test "Argosy owns the quote and limits both options to the same free stock" do
    world = %{Universe.new(0) | skiffs: [], rim_drones: crew(7, 39)}
    study = Argosy.tender_study(world)
    assert study.owner == world.argosy.id
    assert study.capacity == Mass.kg(2000)
    assert study.budget == study.capacity
    assert study.full.pilots == 8
    limited = put_in(world.argosy.tank, Tank.new(200))
    assert %{next_duty: %{pilots: 8}, full: %{pilots: 0}} = Argosy.tender_study(limited)
    assert limited.argosy.delivered == Mass.grams(0)
  end

  test "unpromised stock also leaves room for callers already waiting at Argosy" do
    w = Universe.new(100)

    demand =
      Enum.reduce(w.skiffs, Mass.grams(0), fn s, total ->
        Mass.add(total, Vehicle.fuel_needed(s.vehicle))
      end)

    assert Mass.add(Argosy.spare_stock(w), demand) == w.argosy.tank.contents.remaining
    assert Argosy.spare_stock(put_in(w.argosy.tank, Tank.new(1))) == Mass.grams(0)
  end

  # The 32 independent meters at Fuel03 and their changes since Fuel02.
  # Only the next burn is hypothetical. Replay the previous duty per pilot.
  test "a short fill buys one duty, a full fill leaves enough for a second dispatch" do
    meters =
      Path.join(__DIR__, "fixtures/old_town_meter_delta.csv")
      |> File.stream!()
      |> Stream.drop(1)
      |> Enum.map(fn row ->
        [id, duty, fuel, burn] =
          row |> String.trim() |> String.split(",") |> Enum.map(&String.to_integer/1)

        d = RimDrone.new(div(id - 8100, 10), rem(id, 10), Mass.grams(fuel))
        {id, %{d | duty: duty}, Mass.grams(burn)}
      end)

    roster =
      Map.new(meters, fn {id, d, _} ->
        bed = Enum.find(13..18, &(id in Loom.TrussBeds.ids(&1)))
        {:ok, low} = RimDrone.consider(d, RimDrone.allowance(bed))
        {id, low}
      end)

    burns = Map.new(meters, fn {id, _, burn} -> {id, burn} end)
    assert estimate(roster, 500, :full).pilots == 8

    for {policy, grams, seconds} <- [{:next_duty, 384_689, 208}, {:full, 1_632_689, 832}] do
      plan = estimate(roster, 2000, policy)
      assert plan.pilots == 32
      assert plan.seconds == seconds
      assert plan.amount == Mass.grams(grams)

      {home, tank} =
        Enum.reduce(plan.stops, {%{}, Loom.FuelTank.new(plan.amount, plan.amount)}, fn stop,
                                                                                       {all, tank} ->
          {crew, tank} =
            Enum.map_reduce(stop.pilots, tank, fn {id, amount}, t ->
              d = roster[id]

              {%{d | vehicle: Vehicle.refuel(d.vehicle, amount), state: :ready, next_cost: nil},
               Loom.FuelTank.debit(t, amount)}
            end)

          costs = List.duplicate(RimDrone.allowance(stop.bed), 8)
          {:locked, loaded} = RimDrone.dispatch(crew, stop.duty + 6, costs)

          arrived =
            Map.new(loaded, fn d ->
              back = RimDrone.observe(d, d.duty, :home, burns[d.id])
              assert Mass.at_most?(RimDrone.reserve(), Vehicle.fuel(back.vehicle))
              {:ok, checked} = RimDrone.consider(back, RimDrone.allowance(stop.bed))
              {d.id, checked}
            end)

          {Map.merge(all, arrived), tank}
        end)

      assert tank.remaining == Mass.grams(0)
      next = estimate(home, 2000, :next_duty)

      if policy == :next_duty do
        assert next.pilots == 32
        assert next.amount == Mass.grams(812_577)
      else
        assert Enum.all?(home, fn {_, d} -> d.state == :ready end)
        assert next.pilots == 0
      end
    end
  end
end
