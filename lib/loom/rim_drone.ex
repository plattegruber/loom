defmodule Loom.RimDrone do
  @moduledoc """
  One DT-01 in an eight-shoe construction team. A duty covers the loaded leg
  and empty return. Only a home receipt releases a low drone for service.
  """
  alias Loom.{FuelTank, Mass, Vehicle}
  @enforce_keys [:id, :vehicle]
  defstruct [:id, :vehicle, :requested_at, state: :ready, duty: 0, baseline: nil, next_cost: nil]

  @type t :: %__MODULE__{
          id: pos_integer(),
          vehicle: Vehicle.t(),
          state:
            :ready
            | :locked
            | :seeking
            | :calling
            | :approaching
            | :fueling
            | :departing
            | :returning,
          duty: non_neg_integer(),
          next_cost: Mass.t() | nil,
          baseline: Mass.t() | nil,
          requested_at: integer() | nil
        }
  @spec reserve() :: Mass.t()
  def reserve, do: Mass.kg(40)

  @spec allowance(:magnet | nil | 13..18) :: Mass.t()
  def allowance(:magnet), do: Mass.kg(24)
  def allowance(bed), do: Loom.TrussBeds.allowance(bed)

  @spec new(0..18, 1..8, Mass.t()) :: t()
  def new(lane, shoe, fuel) when lane in 0..18 and shoe in 1..8 do
    vehicle = Vehicle.new(Mass.kg(4390), FuelTank.new(Mass.kg(110), fuel))
    %__MODULE__{id: 8100 + 10 * lane + shoe, vehicle: vehicle, state: available(vehicle)}
  end

  defp available(vehicle) do
    if Mass.at_most?(Vehicle.fuel(vehicle), reserve()), do: :seeking, else: :ready
  end

  @doc "Weigh the next offer against a measured comparable duty and the service reserve."
  @spec consider(t(), Mass.t()) :: {:ok, t()} | :infeasible | :unavailable
  def consider(%{state: :ready} = d, cost) do
    need = Mass.add(cost, reserve())

    cond do
      not Mass.at_most?(need, d.vehicle.tank.capacity) -> :infeasible
      Mass.at_most?(need, Vehicle.fuel(d.vehicle)) -> {:ok, d}
      true -> {:ok, %{d | state: :seeking, next_cost: cost}}
    end
  end

  def consider(_, _), do: :unavailable

  @doc "Lock the entire team or keep everyone ashore. A declined job can still send individual members to the quay."
  @spec dispatch([t()], pos_integer(), [Mass.t()]) ::
          {:locked | :held, [t()]} | :infeasible | :unavailable
  def dispatch(team, n, estimates)
      when length(team) == 8 and length(estimates) == 8 and is_integer(n) and n > 0 do
    ids = Enum.map(team, & &1.id)
    lane = div(List.first(ids), 10)

    if ids == Enum.map(1..8, &(lane * 10 + &1)) and Enum.all?(team, &(&1.duty < n)) do
      reviewed = Enum.zip_with(team, estimates, &consider/2)

      cond do
        :infeasible in reviewed ->
          :infeasible

        :unavailable in reviewed ->
          :unavailable

        true ->
          roster = Enum.map(reviewed, fn {:ok, d} -> d end)

          if Enum.all?(roster, &(&1.state == :ready)) do
            {:locked,
             Enum.map(roster, fn d ->
               {:ok, locked} = attach(d, n)
               locked
             end)}
          else
            {:held, roster}
          end
      end
    else
      :unavailable
    end
  end

  def dispatch(_, _, _), do: :unavailable

  @spec attach(t(), pos_integer()) :: {:ok, t()} | :unavailable
  def attach(%{state: :ready} = d, n) when is_integer(n) and n > d.duty do
    {:ok, %{d | state: :locked, duty: n, baseline: d.vehicle.burned}}
  end

  def attach(_, _), do: :unavailable

  @spec observe(t(), pos_integer(), :installed | :home, Mass.t()) :: t()
  def observe(%{state: :locked, duty: n} = d, n, stage, reading)
      when stage in [:installed, :home] do
    total = Mass.add(d.baseline, reading)

    if Mass.at_most?(d.vehicle.burned, total) do
      vehicle = Vehicle.meter(d.vehicle, total)

      if stage == :home,
        do: %{d | state: available(vehicle), vehicle: vehicle, baseline: nil},
        else: %{d | vehicle: vehicle}
    else
      d
    end
  end

  def observe(d, _, _, _), do: d

  def encode(d),
    do: %{
      state: d.state,
      duty: d.duty,
      next_cost: d.next_cost && Mass.to_grams(d.next_cost),
      baseline: d.baseline && Mass.to_grams(d.baseline),
      requested_at: d.requested_at,
      remaining: Mass.to_grams(Vehicle.fuel(d.vehicle)),
      burned: Mass.to_grams(d.vehicle.burned)
    }

  def restore(id, row) when id in 8101..8288 and rem(id, 10) in 1..8 do
    state =
      Enum.find(
        [:ready, :locked, :seeking, :calling, :approaching, :fueling, :departing, :returning],
        &(to_string(&1) == row["state"])
      )

    v =
      Vehicle.new(
        Mass.kg(4390),
        FuelTank.new(Mass.kg(110), Mass.grams(row["remaining"])),
        Mass.grams(row["burned"])
      )

    base = if row["baseline"] != nil, do: Mass.grams(row["baseline"])

    cost = if row["next_cost"] != nil, do: Mass.grams(row["next_cost"])

    needs =
      if row["next_cost"] != nil do
        match?({:ok, %{state: :seeking}}, consider(%__MODULE__{id: id, vehicle: v}, cost))
      else
        available(v) == :seeking
      end

    valid =
      case state do
        :locked ->
          is_nil(row["next_cost"]) and row["baseline"] != nil and Mass.at_most?(base, v.burned) and
            row["duty"] > 0

        :ready ->
          is_nil(row["next_cost"]) and available(v) == :ready

        s when s in [:seeking, :calling, :approaching] ->
          needs

        s when s in [:fueling, :departing, :returning] ->
          true

        _ ->
          false
      end

    unless valid and is_integer(row["duty"]) and row["duty"] >= 0 and
             (state == :locked or is_nil(row["baseline"])) and
             if(state in [:calling, :approaching, :fueling, :departing, :returning],
               do: is_integer(row["requested_at"]),
               else: is_nil(row["requested_at"])
             ),
           do: raise(ArgumentError, "invalid drone watch")

    %__MODULE__{
      id: id,
      vehicle: v,
      state: state,
      duty: row["duty"],
      next_cost: cost,
      baseline: base,
      requested_at: row["requested_at"]
    }
  end
end
