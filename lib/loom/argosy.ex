defmodule Loom.Argosy do
  @moduledoc "Argosy owns the fuel supply, intake and the policy for assigning its six lanes."
  alias Loom.{BerthRegister, FuelTank, Mass, Refueling, Tank, Universe}
  import Loom.Universe, only: [transmit: 4, replace: 2]
  @enforce_keys [:tank, :gauge, :delivered]
  defstruct [
    :tank,
    :gauge,
    :delivered,
    :stern,
    id: "argosy",
    raw_ice: %{},
    departures: 0,
    batch: 0
  ]

  @type t :: %__MODULE__{
          id: String.t(),
          tank: Tank.t(),
          gauge: map(),
          delivered: Mass.t(),
          stern: map() | nil,
          raw_ice: map(),
          departures: non_neg_integer(),
          batch: non_neg_integer()
        }
  @spec new(integer()) :: t()
  def new(at) do
    tank = Tank.new()
    %__MODULE__{tank: tank, gauge: Tank.read_gauge(tank, at), delivered: Mass.grams(0)}
  end

  @doc """
  Receive the next numbered refinery batch in kg. With `:to_capacity` the refinery
  supplies exactly the remaining space. A repeated batch cannot add fuel twice.
  """
  @spec receive_batch(Universe.t(), pos_integer(), pos_integer() | :to_capacity, integer()) ::
          {:ok, Universe.t()} | {:error, :unexpected_batch | :invalid_quantity | :tank_full}
  def receive_batch(world, number, amount, at) do
    space_kg = Mass.to_kg(FuelTank.space(world.argosy.tank.contents))
    kg = if amount == :to_capacity, do: space_kg, else: amount

    cond do
      number !== world.argosy.batch + 1 ->
        {:error, :unexpected_batch}

      amount == :to_capacity and space_kg == 0 ->
        {:error, :tank_full}

      (not is_integer(kg) and amount != :to_capacity) or kg <= 0 ->
        {:error, :invalid_quantity}

      kg > space_kg ->
        {:error, :tank_full}

      true ->
        updated =
          world
          |> credit(number, Loom.Propellant.grams(kg), at)
          |> transmit(nil, "Supply test", "Batch #{number} received · #{kg} kg")
          |> assign_hangars()

        {:ok, updated}
    end
  end

  @doc false
  def credit(w, number, grams, at)
      when number == w.argosy.batch + 1 and is_integer(grams) and grams > 0 do
    stock = w.argosy.tank
    tank = %{stock | contents: FuelTank.credit(stock.contents, Mass.grams(grams))}
    stamp = max(w.at, at)

    %{
      w
      | at: stamp,
        argosy: %{w.argosy | tank: tank, batch: number, gauge: Tank.read_gauge(tank, stamp)}
    }
  end

  @doc "All connected pumps share this stock debit, timestamped gauge and conserved total."
  @spec dispense(Universe.t(), Mass.t(), integer()) :: Universe.t()
  def dispense(w, amount, t) do
    a = w.argosy
    tank = %{a.tank | contents: FuelTank.debit(a.tank.contents, amount)}
    delivered = Mass.add(a.delivered, amount)

    %{
      w
      | at: max(w.at, t),
        argosy: %{a | tank: tank, gauge: Tank.read_gauge(tank, t), delivered: delivered}
    }
  end

  @doc "Proposed deliverable cargo for Argosy's DT-01 tanker. Flight fuel is separate."
  @spec tender_capacity() :: Mass.t()
  def tender_capacity, do: Mass.kg(2000)

  @doc "Quote one run against Argosy inventory. This grants no authority to move or pump."
  @spec tender_study(Universe.t()) :: %{
          owner: String.t(),
          capacity: Mass.t(),
          budget: Mass.t(),
          next_duty: Loom.Tender.quote(),
          full: Loom.Tender.quote()
        }
  def tender_study(world) do
    budget = Mass.lesser(tender_capacity(), spare_stock(world))
    active = world.relief && world.relief.active

    estimate = fn policy ->
      Loom.Tender.quote(world.rim_drones, active, budget, Loom.Propellant.pump(), policy)
    end

    %{
      owner: world.argosy.id,
      capacity: tender_capacity(),
      budget: budget,
      next_duty: estimate.(:next_duty),
      full: estimate.(:full)
    }
  end

  @doc "For planning only. Leave fuel for grants in progress and everyone already waiting."
  @spec spare_stock(Universe.t()) :: Mass.t()
  def spare_stock(world) do
    stock = world.argosy.tank.contents.remaining
    rows = BerthRegister.customers(world)

    held =
      Enum.reduce(BerthRegister.queue(rows), BerthRegister.promised(rows), fn row, total ->
        Mass.add(total, row.amount)
      end)

    Mass.subtract(stock, Mass.lesser(stock, held))
  end

  @spec assign_hangars(Universe.t()) :: Universe.t()
  def assign_hangars(world) do
    world = put_in(world.argosy.gauge, Tank.read_gauge(world.argosy.tank, world.at))

    world
    |> BerthRegister.customers()
    |> BerthRegister.queue()
    |> Enum.reduce_while(world, &clear_request/2)
  end

  defp clear_request(customer, world) do
    case BerthRegister.clearance(
           BerthRegister.customers(world),
           customer,
           world.argosy.gauge.fuel_kg
         ) do
      {:ok, 3} when customer.kind == :dredger ->
        {:cont, Loom.Service.assign(world)}

      # An occupied H03 need not idle other compatible lanes.
      {:error, :occupied} when customer.kind == :dredger ->
        {:cont, world}

      {:ok, _} when customer.kind == :maintenance ->
        {:cont, Loom.Maintenance.assign(world, customer.id)}

      {:ok, 1} when customer.kind == :tanker ->
        {:cont, Loom.TankerClearance.grant(world, customer)}

      # A large reload waiting for H01 or refinery stock must not block H02.
      {:error, _} when customer.kind == :tanker ->
        {:cont, world}

      {:error, :occupied} when customer.kind in [:maintenance, :rim_drone] ->
        {:cont, world}

      {:ok, lane} ->
        if customer.id in world.air.open do
          {:cont, Loom.QuayRadio.offer(world, customer.id, lane)}
        else
          ship = Enum.find(world.skiffs, &(&1.id == customer.id))
          reservation = Refueling.reserve(ship.activity, lane)
          cleared = %{ship | activity: %{reservation | due_at: world.at + 10 + lane}}

          next =
            world
            |> replace(cleared)
            |> transmit(customer.id, "Watch", "Skiff #{customer.id}, cleared to H#{lane}.")

          {:cont, next}
        end

      {:error, _} ->
        {:halt, world}
    end
  end
end
