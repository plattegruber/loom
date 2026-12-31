defmodule Loom.Argosy do
  @moduledoc """
  Pure rules for one refueling quay. Events at a given second finish in hull order
  before the watch issues clearances. A later request cannot jump a stalled queue.
  """
  alias Loom.{BerthRegister, Refinery, Skiff, Tank}

  @derive Jason.Encoder
  @enforce_keys [:at, :skiffs, :gauge]
  defstruct [
    :at,
    :skiffs,
    :gauge,
    stern: nil,
    expedition: %{},
    raw_ice: %{},
    maintenance: %{},
    post_a: %{},
    post_b: %{},
    tank: %Tank{},
    radio: [],
    delivered_kg: 0,
    departures: 0,
    batch: 0
  ]

  @type transmission :: %{
          at: integer(),
          from: String.t(),
          skiff_id: integer() | nil,
          text: String.t()
        }
  @type t :: %__MODULE__{
          at: integer(),
          skiffs: [Skiff.t()],
          stern: map() | nil,
          raw_ice: map(),
          tank: Tank.t(),
          gauge: %{fuel_kg: integer(), at: integer()},
          radio: [transmission()],
          delivered_kg: non_neg_integer(),
          departures: non_neg_integer(),
          batch: non_neg_integer()
        }

  @doc "Start the shift as eight returning Skiffs call the watch at the same instant."
  @spec new(integer()) :: t()
  def new(at) do
    skiffs = for id <- 1..8, do: %Skiff{id: id, fuel_kg: 200, due_at: at}

    %__MODULE__{at: at, skiffs: skiffs, gauge: Tank.read_gauge(%Tank{}, at)}
    |> Loom.Post.dispatch()
    |> advance(at)
  end

  @doc "Process every deadline up to a Unix second. Repeating or rewinding the target is harmless."
  @spec advance(t(), integer()) :: t()
  def advance(world, target) do
    case next_deadline(world) do
      at when is_integer(at) and at <= target ->
        due = Enum.filter(world.skiffs, &(&1.due_at == at))
        callers = for s <- due, s.phase == :on_route, do: s.id

        due
        |> Enum.sort_by(& &1.id)
        |> Enum.reduce(%{world | at: max(world.at, at)}, &arrive/2)
        |> Refinery.advance(at)
        |> assign_hangars()
        |> acknowledge_waiting(callers)
        |> advance(target)

      _ ->
        world
    end
  end

  @doc "Earliest pending transition, or nil when all vessels are waiting for supply."
  @spec next_deadline(t()) :: integer() | nil
  def next_deadline(world) do
    [Refinery.deadline(world) | Enum.map(world.skiffs, & &1.due_at)]
    |> Enum.reject(&is_nil/1)
    |> Enum.min(fn -> nil end)
  end

  @doc """
  Receive the next numbered refinery batch in kg. With `:to_capacity` the refinery
  supplies exactly the remaining space. A repeated batch cannot add fuel twice.
  """
  @spec receive_batch(t(), pos_integer(), pos_integer() | :to_capacity, integer()) ::
          {:ok, t()} | {:error, :unexpected_batch | :invalid_quantity | :tank_full}
  def receive_batch(world, number, amount, at) do
    space_kg =
      Loom.Propellant.kg(
        Loom.Propellant.grams(world.tank.capacity_kg) - Loom.Propellant.grams(world.tank.fuel_kg)
      )

    kg = if amount == :to_capacity, do: space_kg, else: amount

    cond do
      number !== world.batch + 1 ->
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
      when number == w.batch + 1 and is_integer(grams) and grams > 0 do
    total = Loom.Propellant.grams(w.tank.fuel_kg) + grams
    true = total <= Loom.Propellant.grams(w.tank.capacity_kg)
    tank = %{w.tank | fuel_kg: Loom.Propellant.kg(total)}
    stamp = max(w.at, at)
    %{w | tank: tank, batch: number, at: stamp, gauge: Tank.read_gauge(tank, stamp)}
  end

  defp arrive(%{phase: :on_route} = skiff, world) do
    waiting = Skiff.return_from_route(skiff, world.at)

    world
    |> replace(waiting)
    |> transmit(
      skiff.id,
      "Skiff #{skiff.id}",
      "Requesting #{Skiff.required_kg(waiting)} kg. Standing by."
    )
  end

  defp arrive(%{phase: :approaching} = skiff, world) do
    docked = %{
      skiff
      | phase: :fueling,
        due_at: world.at + max(1, ceil(Skiff.required_kg(skiff) / 2))
    }

    world
    |> replace(docked)
    |> transmit(skiff.id, "Skiff #{skiff.id}", "Docked at H#{skiff.hangar_id}. Line connected.")
  end

  defp arrive(%{phase: :fueling} = skiff, world) do
    # The register has already reserved the full amount. A shortfall is a broken invariant.
    {:ok, tank, full} = Tank.transfer(world.tank, skiff)
    kg = Skiff.required_kg(skiff)

    %{world | tank: tank, delivered_kg: world.delivered_kg + kg}
    |> replace(%{full | phase: :departing, due_at: world.at + 10})
    |> transmit(skiff.id, "Watch", "Skiff #{skiff.id}, #{kg} kg transferred. Clear to depart.")
  end

  defp arrive(%{phase: :departing} = skiff, world) do
    away = %{
      skiff
      | phase: :on_route,
        hangar_id: nil,
        requested_at: nil,
        due_at: world.at + 24 + skiff.id
    }

    %{world | departures: world.departures + 1}
    |> replace(away)
    |> transmit(skiff.id, "Skiff #{skiff.id}", "Clear of H#{skiff.hangar_id}. Resuming mail run.")
  end

  def assign_hangars(world) do
    world = %{world | gauge: Tank.read_gauge(world.tank, world.at)}

    world
    |> BerthRegister.customers()
    |> BerthRegister.queue()
    |> Enum.reduce_while(world, &clear_request/2)
  end

  defp clear_request(skiff, world) do
    case BerthRegister.clearance(BerthRegister.customers(world), skiff, world.gauge.fuel_kg) do
      {:ok, 3} when skiff.id == :dredger ->
        {:cont, Loom.Service.assign(world)}

      # An occupied H03 need not idle other compatible lanes.
      {:error, :occupied} when skiff.id == :dredger ->
        {:cont, world}

      {:ok, _} when is_binary(skiff.id) ->
        {:cont, Loom.Maintenance.assign(world, skiff.id)}

      {:error, :occupied} when is_binary(skiff.id) ->
        {:cont, world}

      {:ok, lane} ->
        cleared = %{skiff | phase: :approaching, hangar_id: lane, due_at: world.at + 10 + lane}

        next =
          world
          |> replace(cleared)
          |> transmit(skiff.id, "Watch", "Skiff #{skiff.id}, cleared to H#{lane}.")

        {:cont, next}

      {:error, _} ->
        {:halt, world}
    end
  end

  defp acknowledge_waiting(world, callers) do
    world.skiffs
    |> BerthRegister.queue()
    |> Enum.filter(&(&1.id in callers))
    |> Enum.reduce(world, fn caller, current ->
      transmit(
        current,
        caller.id,
        "Watch",
        "Skiff #{caller.id}, hold outside the lanes. You are in the queue."
      )
    end)
  end

  def replace(world, skiff) do
    %{
      world
      | skiffs: Enum.map(world.skiffs, fn old -> if old.id == skiff.id, do: skiff, else: old end)
    }
  end

  def transmit(world, id, from, text) do
    message = %{at: world.at, skiff_id: id, from: from, text: text}
    %{world | radio: [message | Enum.take(world.radio, 59)]}
  end
end
