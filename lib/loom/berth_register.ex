defmodule Loom.BerthRegister do
  @moduledoc "Argosy assigns a compatible free lane and accounts for every promised gram."
  alias Loom.{Mass, Skiff, Vehicle}

  defmodule Entry do
    @moduledoc "One read-only view of a customer's active visit and ordered set of compatible approaches."
    @enforce_keys [:kind, :id, :phase, :lanes, :amount]
    defstruct [:kind, :id, :phase, :lanes, :amount, :requested_at, :hangar_id, :due_at]

    @type t :: %__MODULE__{
            kind: :courier | :maintenance | :dredger | :rim_drone | :tanker,
            id: pos_integer() | :dredger | String.t(),
            phase: Skiff.phase() | :reserved,
            lanes: [1..6],
            amount: Mass.t(),
            requested_at: integer() | nil,
            hangar_id: 1..6 | nil,
            due_at: integer() | nil
          }
  end

  @type customer :: Skiff.t() | Entry.t()
  @spec customer(customer()) :: Entry.t()
  def customer(%Skiff{} = s),
    do: %Entry{
      kind: :courier,
      id: s.id,
      phase: s.activity.phase,
      hangar_id: Skiff.berth(s),
      requested_at: Skiff.requested_at(s),
      lanes: preferred(s.pilot.last_berth),
      due_at: s.activity.due_at,
      amount: Vehicle.fuel_needed(s.vehicle)
    }

  def customer(%Entry{} = entry), do: entry

  defp preferred(nil), do: Enum.to_list(1..6)

  defp preferred(h),
    do: Enum.sort_by(1..6, fn n -> {div(n - 1, 3) != div(h - 1, 3), abs(n - h)} end)

  @spec customers(Loom.Universe.t()) :: [Entry.t()]
  def customers(w) do
    couriers =
      Enum.flat_map(w.skiffs, fn s ->
        # An unfinished call has not reached the desk. A spoken grant holds
        # both the berth and the fuel until the readback authorizes movement.
        case Loom.Radio.commitment(w.air, s.id) do
          :calling -> []
          {:held, lane} -> [%{customer(s) | phase: :reserved, hangar_id: lane}]
          nil -> [customer(s)]
        end
      end)

    couriers ++
      Loom.Service.customer(w) ++
      Loom.Maintenance.customers(w) ++
      drone_visits(w) ++
      Loom.TankerClearance.customers(w)
  end

  defp drone_visits(w) do
    for {id, d} <- w.rim_drones,
        not Loom.MobileService.mobile?(w, id),
        d.state in [:calling, :approaching, :fueling, :departing],
        commitment <- [Loom.Radio.commitment(w.air, id)],
        commitment != :calling do
      phase =
        case {d.state, commitment} do
          {p, _} when p in [:approaching, :fueling, :departing] -> p
          {:calling, {:held, 2}} -> :reserved
          {:calling, nil} -> :waiting
        end

      # The vehicle keeps consuming propellant on approach. Reserve a tank
      # ceiling until a measured dock quantity is available.
      %Entry{
        kind: :rim_drone,
        id: id,
        phase: phase,
        lanes: [2],
        requested_at: d.requested_at,
        hangar_id: if(phase != :waiting, do: 2),
        amount:
          if(phase == :fueling, do: Vehicle.fuel_needed(d.vehicle), else: d.vehicle.tank.capacity)
      }
    end
  end

  @spec required(customer()) :: number()
  def required(s), do: Mass.to_kg(customer(s).amount)

  @doc "Arrival order, breaking ties by the existing stable vessel ID."
  @spec queue([customer()]) :: [Entry.t()]
  def queue(customers) do
    customers
    |> Enum.map(&customer/1)
    |> Enum.filter(&(&1.phase == :waiting))
    |> Enum.sort_by(&{&1.requested_at, &1.id})
  end

  @doc "Only an actual departure frees a reserved lane. Compare exact gram totals even for fractional gauge readings."
  @spec clearance([customer()], customer(), number()) ::
          {:ok, 1..6} | {:error, :occupied | :insufficient_fuel}
  def clearance(customers, request, gauge_kg) do
    order = customer(request)
    occupied = MapSet.new(customers, &customer(&1).hangar_id)
    free = Enum.find(order.lanes, &(!MapSet.member?(occupied, &1)))
    committed = Mass.add(promised(customers), order.amount)

    cond do
      is_nil(free) -> {:error, :occupied}
      Mass.to_grams(committed) > Mass.to_grams(Mass.kg(gauge_kg)) -> {:error, :insufficient_fuel}
      true -> {:ok, free}
    end
  end

  @spec promised_kg([customer()]) :: number()
  def promised_kg(rows), do: Mass.to_kg(promised(rows))

  @spec promised([customer()]) :: Mass.t()
  def promised(rows) do
    for row <- Enum.map(rows, &customer/1),
        row.phase in [:reserved, :approaching, :fueling],
        reduce: Mass.grams(0) do
      total -> Mass.add(total, row.amount)
    end
  end
end
