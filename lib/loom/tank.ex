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

  # The connected spheres share one supply gauge until individual tanks fly.
  # Capacity and stock change in one snapshot. Reopening it never adds fuel.
  def commission(%{tank: %__MODULE__{id: "TK-01", capacity_kg: 60_000} = old} = w) do
    opening = 9 * old.capacity_kg
    total = Loom.Propellant.grams(old.fuel_kg) + Loom.Propellant.grams(opening)
    bank = %{old | id: "TK-01–10", capacity_kg: 600_000, fuel_kg: Loom.Propellant.kg(total)}

    %{w | tank: bank}
    |> Loom.Argosy.assign_hangars()
    |> Loom.Argosy.transmit(
      nil,
      "Watch",
      "Nine more tanks connected with 540,000 kg of opening stock."
    )
  end

  def commission(w), do: w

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
