defmodule Loom.Skiff do
  @moduledoc "A courier. Its current delivery and physical cargo survive a change of activity."
  alias Loom.{CargoHold, Delivery, FuelTank, MailRun, Mass, Refueling, Vehicle}

  defmodule Pilot do
    @moduledoc "The rack approach is stable. The last berth is a preference for the next fuel stop."
    @enforce_keys [:rack_approach]
    defstruct [:rack_approach, :last_berth, :last_fill]

    @type t :: %__MODULE__{
            rack_approach: 1..6,
            last_berth: 1..6 | nil,
            last_fill: Loom.Mass.t() | nil
          }
  end

  @enforce_keys [:id, :vehicle, :pilot]
  defstruct [
    :id,
    :vehicle,
    :pilot,
    :current_delivery,
    :last_receipt,
    cargo: %CargoHold{},
    activity: %MailRun{},
    deliveries: 0
  ]

  @type phase :: :on_route | Refueling.phase()
  @type t :: %__MODULE__{
          id: pos_integer(),
          vehicle: Vehicle.t(),
          pilot: Pilot.t(),
          activity: MailRun.t() | Refueling.t(),
          current_delivery: Delivery.t() | nil,
          cargo: CargoHold.t(),
          last_receipt: Delivery.Receipt.t() | nil,
          deliveries: non_neg_integer()
        }

  @spec new(pos_integer()) :: t()
  def new(id) when is_integer(id) and id > 0 do
    capacity = Mass.kg(200)

    %__MODULE__{
      id: id,
      vehicle: Vehicle.new(Mass.kg(10_800), FuelTank.new(capacity, capacity)),
      pilot: %Pilot{rack_approach: if(id <= 4, do: 1, else: 4)}
    }
  end

  @spec mass_kg(t()) :: number()
  def mass_kg(s), do: Mass.to_kg(Vehicle.mass(s.vehicle, CargoHold.mass(s.cargo)))
  @spec fuel_kg(t()) :: number()
  def fuel_kg(s), do: Mass.to_kg(s.vehicle.tank.remaining)
  @spec required_kg(t()) :: number()
  def required_kg(s), do: Mass.to_kg(FuelTank.space(s.vehicle.tank))
  @spec berth(t()) :: 1..6 | nil
  def berth(%{activity: %Refueling{reservation: %{hangar_id: h}}}), do: h
  def berth(_), do: nil
  @spec requested_at(t()) :: integer() | nil
  def requested_at(%{activity: %Refueling{request: request}}), do: request.requested_at
  def requested_at(_), do: nil

  @doc "The test control and forecast set a reading without inventing engine burn."
  @spec with_fuel(t(), Mass.t()) :: t()
  def with_fuel(s, amount),
    do: put_in(s.vehicle.tank, FuelTank.new(s.vehicle.tank.capacity, amount))

  @spec clear_lane(t()) :: t()
  def clear_lane(%{activity: %Refueling{phase: :departing} = visit} = s) do
    pilot = %{s.pilot | last_berth: berth(s), last_fill: visit.transfer.loaded}
    %{s | activity: %MailRun{}, pilot: pilot}
  end
end
