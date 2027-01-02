defmodule Loom.Tanker do
  @moduledoc """
  An Argosy vessel. The cargo meter is independent of the flight tank.
  Commissioning inventory crosses the boundary once, with its vessel.
  A return ends at an exterior hold until the loading adapter is fitted.
  """
  alias Loom.{FuelTank, Mass, Vehicle}
  @enforce_keys [:id, :vehicle, :cargo]
  defstruct [:id, :vehicle, :cargo, cycle: 1, mode: :parked, leg: 0, travel: 0, speed: 0]

  @type t :: %__MODULE__{
          id: 1..2,
          vehicle: Vehicle.t(),
          cargo: FuelTank.t(),
          cycle: pos_integer(),
          mode: :parked | :returning,
          leg: 0..4,
          travel: non_neg_integer(),
          speed: non_neg_integer()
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
      vehicle: Vehicle.new(dry, FuelTank.new(flight, flight))
    }
  end

  def order(s) do
    "K,#{s.id},#{s.cycle},#{s.mode},#{Mass.to_grams(s.cargo.remaining)},#{Mass.to_grams(Vehicle.fuel(s.vehicle))},#{Mass.to_grams(s.vehicle.burned)}"
  end

  def release(%{mode: :parked} = s) do
    # A load below the next usable duty margin belongs back at Argosy.
    if Mass.to_grams(s.cargo.remaining) < 40000, do: %{s | mode: :returning}, else: s
  end

  def release(s), do: s

  def observe(%{mode: :returning} = s, [id, cycle, leg, travel, v, g, 0])
      when id == s.id and cycle == s.cycle and leg in 0..4 and travel in 0..100_000_000 and
             v in 0..12000 and g in 0..100_000_000 do
    if (leg > s.leg or (leg == s.leg and travel >= s.travel)) and
         g >= Mass.to_grams(s.vehicle.burned) and (leg != 4 or (travel == 0 and v == 0)) do
      %{s | leg: leg, travel: travel, speed: v, vehicle: Vehicle.meter(s.vehicle, Mass.grams(g))}
    else
      s
    end
  end

  def observe(s, _), do: s

  def encode(s) do
    %{
      id: s.id,
      cycle: s.cycle,
      mode: s.mode,
      cargo_g: Mass.to_grams(s.cargo.remaining),
      burn_g: Mass.to_grams(s.vehicle.burned),
      leg: s.leg,
      travel: s.travel,
      speed: s.speed
    }
  end

  def restore(%{
        "id" => id,
        "cycle" => 1,
        "mode" => mode,
        "cargo_g" => amount,
        "burn_g" => burn,
        "leg" => leg,
        "travel" => travel,
        "speed" => v
      })
      when mode in ["parked", "returning"] do
    s = new(id)
    s = %{s | cargo: FuelTank.new(s.cargo.capacity, Mass.grams(amount))}

    result =
      if mode == "parked",
        do: s,
        else: observe(%{s | mode: :returning}, [id, 1, leg, travel, v, burn, 0])

    true =
      {leg, travel, v, burn} ==
        {result.leg, result.travel, result.speed, Mass.to_grams(result.vehicle.burned)}

    result
  end
end
