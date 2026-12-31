defmodule Loom.FleetPropertiesTest do
  use ExUnit.Case, async: true
  alias Loom.{Argosy, FuelTank, Mass, Pump, Refueling, Skiff, Universe, Vehicle}

  # Fixed independent seeds keep the cases reproducible across runs and test order.
  test "the last berth respects the queue and every promised gram for any roster order" do
    initial = Universe.new(100)

    for seed <- 1..128 do
      :rand.seed(:exsss, {seed, 42, 17})
      [free | occupied] = Enum.shuffle(1..6)
      {residents, visitors} = Enum.split(Enum.shuffle(initial.skiffs), 5)

      berthed =
        Enum.zip_with(residents, occupied, fn s, h ->
          %{s | activity: Refueling.reserve(Refueling.request(10), h)}
        end)

      requests =
        for s <- visitors do
          visit = Refueling.request(20 + :rand.uniform(2))
          Skiff.with_fuel(%{s | activity: visit}, Mass.grams(:rand.uniform(90_000)))
        end

      first = Enum.min_by(requests, &{Skiff.requested_at(&1), &1.id})

      needed =
        Enum.sum(for s <- [first | berthed], do: 200_000 - Mass.to_grams(Vehicle.fuel(s.vehicle)))

      for margin <- [-1, 0, 1],
          roster <- [berthed ++ requests, Enum.shuffle(requests ++ berthed)] do
        stock = FuelTank.new(Mass.kg(60_000), Mass.grams(needed + margin))
        world = put_in(%{initial | skiffs: roster}.argosy.tank.contents, stock)
        next = Argosy.assign_hangars(world)
        winners = for s <- next.skiffs, Skiff.berth(s) == free, do: s.id
        expected = if margin < 0, do: [], else: [first.id]
        assert winners == expected, "seed #{seed}, stock margin #{margin} g"
        assert next.argosy.tank.contents == stock
        assert Argosy.assign_hangars(next) == next
      end
    end
  end

  test "a metered transfer conserves fuel and is independent of the number of clock ticks" do
    for seed <- 1..512 do
      :rand.seed(:exsss, {seed, 71, 9})
      rate = :rand.uniform(20_000)
      space = :rand.uniform(200_001) - 1
      stock = :rand.uniform(200_001) - 1
      seconds = :rand.uniform(120) - 1
      split = :rand.uniform(seconds + 1) - 1
      pump = Pump.new(Mass.grams(rate))
      source = FuelTank.new(Mass.kg(200), Mass.grams(stock))
      dest = FuelTank.new(Mass.kg(200), Mass.grams(200_000 - space))

      transfer = fn dt, {from, to} ->
        amount = Pump.amount(pump, dt, FuelTank.space(to), from.remaining)
        {FuelTank.debit(from, amount), FuelTank.credit(to, amount)}
      end

      {left, filled} = transfer.(seconds, {source, dest})

      assert {left, filled} == Enum.reduce([split, 0, seconds - split], {source, dest}, transfer),
             "seed #{seed}"

      assert Mass.to_grams(left.remaining) == stock - Enum.min([stock, rate * seconds, space]),
             "seed #{seed}"

      assert Mass.add(left.remaining, filled.remaining) ==
               Mass.add(source.remaining, dest.remaining),
             "seed #{seed}"
    end
  end
end
