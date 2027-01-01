defmodule Loom.Tender do
  @moduledoc """
  Compare cargo loads against the home meters. This is a quote, with no
  reservation or pumping authority. A stop serves one complete carrier.
  """
  alias Loom.{Mass, Pump, RimDrone, TrussBeds, Vehicle}

  @type policy :: :next_duty | :full
  @type stop :: %{
          bed: 13..18 | :magnet,
          duty: non_neg_integer(),
          pilots: [{pos_integer(), Mass.t()}],
          amount: Mass.t(),
          seconds: non_neg_integer()
        }
  @type quote :: %{
          stops: [stop()],
          eligible: non_neg_integer(),
          amount: Mass.t(),
          pilots: non_neg_integer(),
          seconds: non_neg_integer()
        }

  # An identical pump is assumed at every shoe, used one at a time.
  # Cheapest complete crews first maximizes the number across the fuel gate.
  @spec quote(map(), pos_integer() | nil, Mass.t(), Pump.t(), policy()) :: quote()
  def quote(roster, away, budget, pump, policy) when policy in [:next_duty, :full] do
    beds = [:magnet | Enum.map(TrussBeds.lanes(), &TrussBeds.bed/1)]

    eligible =
      for bed <- beds,
          ids = ids(bed),
          not Enum.member?(ids, away),
          crew = Enum.map(ids, &roster[&1]),
          home?(crew),
          stop = stop(bed, crew, pump, policy),
          stop != nil do
        stop
      end

    empty = %{stops: [], eligible: length(eligible), amount: Mass.grams(0), pilots: 0, seconds: 0}

    plan =
      eligible
      |> Enum.sort_by(&{Mass.to_grams(&1.amount), &1.bed})
      |> Enum.reduce_while(empty, fn s, total ->
        load = Mass.add(total.amount, s.amount)

        if Mass.at_most?(load, budget) do
          {:cont,
           %{
             total
             | stops: [s | total.stops],
               amount: load,
               pilots: total.pilots + length(s.pilots),
               seconds: total.seconds + s.seconds
           }}
        else
          {:halt, total}
        end
      end)

    %{plan | stops: Enum.reverse(plan.stops)}
  end

  defp ids(:magnet), do: 8171..8178
  defp ids(bed), do: TrussBeds.ids(bed)

  defp home?([%RimDrone{duty: n} | _] = crew) when n > 0 do
    Enum.all?(crew, &match?(%RimDrone{state: s, duty: ^n} when s in [:ready, :seeking], &1)) and
      Enum.any?(crew, &(&1.state == :seeking))
  end

  defp home?(_), do: false

  defp stop(bed, [%{duty: duty} | _] = crew, pump, policy) do
    costs = Enum.map(crew, &(&1.next_cost || RimDrone.allowance(bed)))

    # Check a private copy through the same gate as the truss dispatcher.
    # A stale estimate or a short "ready" member invalidates the entire stop.
    trial =
      Enum.zip_with(crew, costs, fn d, cost ->
        amount = order(d, cost, policy)
        ready = %{d | vehicle: Vehicle.refuel(d.vehicle, amount), state: :ready, next_cost: nil}
        {ready, amount}
      end)

    pilots = for {d, m} <- trial, Mass.to_grams(m) > 0, do: {d.id, m}
    roster = Enum.map(trial, &elem(&1, 0))

    if pilots != [] and match?({:locked, _}, RimDrone.dispatch(roster, duty + 1, costs)) do
      %{
        bed: bed,
        duty: duty,
        pilots: pilots,
        amount: Enum.reduce(pilots, Mass.grams(0), fn {_, m}, a -> Mass.add(m, a) end),
        seconds: Enum.reduce(pilots, 0, fn {_, m}, s -> s + Pump.seconds(pump, m) end)
      }
    end
  end

  defp order(%{state: :ready}, _, _), do: Mass.grams(0)
  defp order(d, _, :full), do: Vehicle.fuel_needed(d.vehicle)

  defp order(d, cost, :next_duty) do
    target = Mass.add(cost, RimDrone.reserve())
    short = Mass.subtract(target, Mass.lesser(target, Vehicle.fuel(d.vehicle)))
    Mass.lesser(short, Vehicle.fuel_needed(d.vehicle))
  end
end
