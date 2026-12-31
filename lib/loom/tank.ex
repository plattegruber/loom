defmodule Loom.Tank do
  @moduledoc "Identified fuel storage. Connected spheres share a single supply gauge."
  alias Loom.{FuelTank, Mass, Skiff, Vehicle}
  @enforce_keys [:contents]
  defstruct [:contents, id: "TK-01", owner: "Argosy"]
  @type t :: %__MODULE__{id: String.t(), owner: String.t(), contents: FuelTank.t()}
  @spec new(number(), number()) :: t()
  def new(stock_kg \\ 48_000, capacity_kg \\ 60_000),
    do: %__MODULE__{contents: FuelTank.new(Mass.kg(capacity_kg), Mass.kg(stock_kg))}

  @spec stock_kg(t()) :: number()
  def stock_kg(tank), do: Mass.to_kg(tank.contents.remaining)
  @spec capacity_kg(t()) :: number()
  def capacity_kg(tank), do: Mass.to_kg(tank.contents.capacity)

  @doc "Bring nine full spheres online exactly once."
  @spec commission(Loom.Universe.t()) :: Loom.Universe.t()
  def commission(%{argosy: %{tank: %__MODULE__{id: "TK-01"} = old}} = w) do
    if capacity_kg(old) == 60_000 do
      stock = Mass.add(old.contents.remaining, Mass.kg(540_000))
      bank = %{old | id: "TK-01–10", contents: FuelTank.new(Mass.kg(600_000), stock)}

      put_in(w.argosy.tank, bank)
      |> Loom.Argosy.assign_hangars()
      |> Loom.Universe.transmit(
        nil,
        "Watch",
        "Nine more tanks connected with 540,000 kg of opening stock."
      )
    else
      w
    end
  end

  def commission(w), do: w

  @spec read_gauge(t(), integer()) :: %{fuel_kg: number(), at: integer()}
  def read_gauge(tank, at), do: %{fuel_kg: stock_kg(tank), at: at}

  @doc "An atomic full transfer for the timetable simulation."
  @spec transfer(t(), Skiff.t()) :: {:ok, t(), Skiff.t()} | {:error, :insufficient_fuel}
  def transfer(tank, s) do
    amount = Vehicle.fuel_needed(s.vehicle)

    if Mass.to_grams(amount) <= Mass.to_grams(tank.contents.remaining) do
      {:ok, %{tank | contents: FuelTank.debit(tank.contents, amount)},
       %{s | vehicle: Vehicle.refuel(s.vehicle, amount)}}
    else
      {:error, :insufficient_fuel}
    end
  end
end
