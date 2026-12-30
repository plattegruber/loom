defmodule Loom.Tank do
  @moduledoc "A detachable fuel store. Its gauge reports an observation at a specific instant."
  alias Loom.Skiff

  @derive Jason.Encoder
  defstruct id: "TK-01", owner: "Argosy", fuel_kg: 48_000, capacity_kg: 60_000

  @type t :: %__MODULE__{
          id: String.t(),
          owner: String.t(),
          fuel_kg: non_neg_integer(),
          capacity_kg: pos_integer()
        }

  @doc "Read the gauge in kilograms at the given Unix second."
  @spec read_gauge(t(), integer()) :: %{fuel_kg: non_neg_integer(), at: integer()}
  def read_gauge(tank, at), do: %{fuel_kg: tank.fuel_kg, at: at}

  @doc "Fill the Skiff in one transfer or leave both stores untouched."
  @spec transfer(t(), Skiff.t()) :: {:ok, t(), Skiff.t()} | {:error, :insufficient_fuel}
  def transfer(tank, skiff) do
    kg = Skiff.required_kg(skiff)

    if kg <= tank.fuel_kg do
      {:ok, %{tank | fuel_kg: tank.fuel_kg - kg}, %{skiff | fuel_kg: skiff.fuel_kg + kg}}
    else
      {:error, :insufficient_fuel}
    end
  end
end
