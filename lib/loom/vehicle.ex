defmodule Loom.Vehicle do
  @moduledoc "Mass and cumulative engine accounting. A vehicle can fly with an empty tank."
  alias Loom.{FuelTank, Mass}

  @enforce_keys [:dry_mass, :tank, :burned]
  defstruct [:dry_mass, :tank, :burned]
  @type t :: %__MODULE__{dry_mass: Mass.t(), tank: FuelTank.t(), burned: Mass.t()}

  @spec new(Mass.t(), FuelTank.t(), Mass.t()) :: t()
  def new(dry, %FuelTank{} = tank, burned \\ Mass.grams(0)) do
    if Mass.to_grams(dry) == 0, do: raise(ArgumentError, "a hull must have mass")
    Mass.to_grams(burned)
    %__MODULE__{dry_mass: dry, tank: tank, burned: burned}
  end

  @spec mass(t(), Mass.t()) :: Mass.t()
  def mass(v, cargo), do: v.dry_mass |> Mass.add(v.tank.remaining) |> Mass.add(cargo)

  @doc "Only a fresh meter increase costs fuel. Keep metering at zero to avoid charging it again after service."
  @spec meter(t(), Mass.t()) :: t()
  def meter(v, reading) do
    if Mass.to_grams(reading) > Mass.to_grams(v.burned) do
      spent = Mass.lesser(Mass.subtract(reading, v.burned), v.tank.remaining)
      %{v | tank: FuelTank.debit(v.tank, spent), burned: reading}
    else
      v
    end
  end

  @spec refuel(t(), Mass.t()) :: t()
  def refuel(v, amount), do: %{v | tank: FuelTank.credit(v.tank, amount)}
end
