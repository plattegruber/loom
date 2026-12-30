defmodule Loom.Skiff do
  @moduledoc "A courier on a repeated mail run. All deadlines are UTC Unix seconds."
  @derive Jason.Encoder
  @enforce_keys [:id, :fuel_kg, :due_at]
  defstruct [:id, :fuel_kg, :due_at, :requested_at, :hangar_id, phase: :on_route]

  @type phase :: :on_route | :waiting | :approaching | :fueling | :departing
  @type t :: %__MODULE__{
          id: pos_integer(),
          fuel_kg: non_neg_integer(),
          due_at: integer() | nil,
          requested_at: integer() | nil,
          hangar_id: 1..6 | nil,
          phase: phase()
        }

  @doc "Kilograms required to fill this Skiff to its 200 kg capacity."
  @spec required_kg(t()) :: non_neg_integer()
  def required_kg(skiff), do: 200 - skiff.fuel_kg

  @doc "Model the completed mail run before the next call to Argosy."
  @spec return_from_route(t(), integer()) :: t()
  def return_from_route(skiff, at) do
    burn_kg = 30 + 10 * skiff.id
    %{skiff | phase: :waiting, requested_at: at, due_at: nil, fuel_kg: skiff.fuel_kg - burn_kg}
  end
end
