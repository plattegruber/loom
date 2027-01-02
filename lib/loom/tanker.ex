defmodule Loom.Tanker do
  @moduledoc """
  Argosy owns the cargo. The pilot burns a separate supply. A cycle begins
  on station and ends only on the measured return from H01. Flight meters
  on the wire are relative to that cycle. The vehicle keeps a lifetime meter.
  """
  alias Loom.{FuelTank, Mass, Pump, Vehicle}
  @enforce_keys [:id, :vehicle, :cargo]
  defstruct [
    :id,
    :vehicle,
    :cargo,
    cycle: 1,
    mode: :parked,
    leg: 0,
    travel: 0,
    speed: 0,
    paid_s: 0,
    baseline: nil
  ]

  @legs %{
    parked: 0..0,
    returning: 0..4,
    approaching: 4..8,
    loading: 8..8,
    departing: 8..12,
    outbound: 12..17
  }
  @type t :: %__MODULE__{
          id: 1..2,
          vehicle: Vehicle.t(),
          cargo: FuelTank.t(),
          cycle: pos_integer(),
          mode: :parked | :returning | :approaching | :loading | :departing | :outbound,
          leg: 0..17,
          travel: non_neg_integer(),
          speed: non_neg_integer(),
          paid_s: non_neg_integer(),
          baseline: Mass.t()
        }
  def station(1), do: [-8400, -120_000, -29900]
  def station(2), do: [-7800, -119_500, -29600]

  def new(id) when id in 1..2 do
    dry = Mass.kg(if id == 1, do: 35000, else: 39000)
    capacity = Mass.kg(2000 * id)
    flight = Mass.kg(4000)

    %__MODULE__{
      id: id,
      cargo: FuelTank.new(capacity, capacity),
      baseline: Mass.grams(0),
      vehicle: Vehicle.new(dry, FuelTank.new(flight, flight))
    }
  end

  defp burn(s), do: Mass.subtract(s.vehicle.burned, s.baseline) |> Mass.to_grams()

  def order(s) do
    "K,#{s.id},#{s.cycle},#{s.mode},#{Mass.to_grams(s.cargo.remaining)},#{Mass.to_grams(Vehicle.fuel(s.vehicle))},#{burn(s)}"
  end

  def release(%{mode: :parked} = s) do
    if Mass.to_grams(s.cargo.remaining) < 40000, do: %{s | mode: :returning}, else: s
  end

  def release(s), do: s

  def observe(s, [id, cycle, leg, d, v, g, contact | head])
      when id == s.id and cycle == s.cycle and s.mode != :parked and leg in 0..17 and
             d in 0..100_000_000 and v in 0..12000 and g in 0..100_000_000 and contact in 0..1 do
    with true <- leg in @legs[s.mode],
         true <- leg > s.leg or (leg == s.leg and d >= s.travel),
         true <- g >= burn(s),
         true <- s.mode != :loading or g == burn(s),
         true <-
           leg not in [4, 8, 12, 17] or v == 0 or
             (leg == 4 and s.mode == :approaching) or (leg == 12 and s.mode == :outbound),
         true <-
           leg not in [4, 8, 12, 17] or d == 0 or
             (leg == 4 and s.mode == :approaching) or (leg == 12 and s.mode == :outbound),
         true <- leg == 8 or (contact == 0 and head == []) do
      vehicle = Vehicle.meter(s.vehicle, Mass.add(s.baseline, Mass.grams(g)))
      next = %{s | leg: leg, travel: d, speed: v, vehicle: vehicle}

      case {s.mode, leg, contact, head} do
        {:approaching, 8, 1, [29650, gap, 1, 0]} when gap in 0..2 ->
          %{next | mode: :loading}

        {:departing, 12, 0, []} ->
          %{next | mode: :outbound}

        {:outbound, 17, 0, []} ->
          %{next | mode: :parked, leg: 0, cycle: s.cycle + 1, paid_s: 0, baseline: vehicle.burned}

        _ ->
          next
      end
    else
      _ -> s
    end
  end

  def observe(s, _), do: s

  # One pump. Restore the pilot's flight reserve first, then credit cargo.
  def settle(
        %{mode: :loading, id: id, cycle: cycle} = s,
        [id, cycle, 8, 0, 0, g, 1, 29650, gap, 1, seconds],
        stock
      )
      when gap in 0..2 and seconds in 1..8191 and seconds > s.paid_s do
    if g == burn(s) and s.speed == 0 and s.leg == 8 do
      flight = Vehicle.fuel_needed(s.vehicle)
      need = Mass.add(flight, FuelTank.space(s.cargo))
      amount = Pump.amount(Pump.standard(), seconds - s.paid_s, need, stock)
      first = Mass.lesser(flight, amount)
      cargo = FuelTank.credit(s.cargo, Mass.subtract(amount, first))
      mode = if amount == need, do: :departing, else: :loading

      {%{
         s
         | vehicle: Vehicle.refuel(s.vehicle, first),
           cargo: cargo,
           mode: mode,
           paid_s: seconds
       }, amount}
    else
      {s, Mass.grams(0)}
    end
  end

  def settle(s, _, _), do: {s, Mass.grams(0)}

  def encode(s) do
    %{
      id: s.id,
      cycle: s.cycle,
      mode: s.mode,
      cargo_g: Mass.to_grams(s.cargo.remaining),
      fuel_g: Mass.to_grams(Vehicle.fuel(s.vehicle)),
      baseline_g: Mass.to_grams(s.baseline),
      burn_g: burn(s),
      leg: s.leg,
      travel: s.travel,
      speed: s.speed,
      paid_s: s.paid_s
    }
  end

  def restore(
        %{
          "id" => id,
          "cycle" => cycle,
          "mode" => mode,
          "cargo_g" => amount,
          "burn_g" => g,
          "leg" => leg,
          "travel" => travel,
          "speed" => v
        } = row
      )
      when cycle in 1..16_777_215 and travel in 0..100_000_000 and
             v in 0..12000 and g in 0..100_000_000 do
    s = new(id)
    {phase, range} = Enum.find(@legs, fn {p, _} -> to_string(p) == mode end)
    paid = Map.get(row, "paid_s", 0)
    true = leg in range and paid in 0..8191
    true = leg != 8 or {travel, v} == {0, 0}
    true = phase in [:loading, :departing, :outbound] or paid == 0
    true = phase != :parked or {travel, v, g} == {0, 0, 0}
    baseline = Mass.grams(Map.get(row, "baseline_g", 0))
    fuel = Mass.grams(Map.get(row, "fuel_g", max(0, 4_000_000 - g)))

    vehicle =
      Vehicle.new(
        s.vehicle.dry_mass,
        FuelTank.new(s.vehicle.tank.capacity, fuel),
        Mass.add(baseline, Mass.grams(g))
      )

    %{
      s
      | cargo: FuelTank.new(s.cargo.capacity, Mass.grams(amount)),
        vehicle: vehicle,
        baseline: baseline,
        leg: leg,
        travel: travel,
        speed: v,
        cycle: cycle,
        mode: phase,
        paid_s: paid
    }
  end
end
