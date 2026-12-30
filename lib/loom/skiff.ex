defmodule Loom.Skiff do
  @moduledoc "A courier on a repeated mail run. All deadlines are UTC Unix seconds."
  @derive Jason.Encoder
  @enforce_keys [:id, :fuel_kg, :due_at]
  defstruct [
    :id,
    :fuel_kg,
    :due_at,
    :requested_at,
    :hangar_id,
    phase: :on_route,
    last_bay: nil,
    burned_g: 0,
    loaded_g: 0,
    pump_at: nil,
    dry_mass_kg: 10_800,
    directive: nil,
    payload: nil,
    deliveries: 0,
    picked_at: nil,
    delivered_at: nil
  ]

  @type phase :: :on_route | :waiting | :approaching | :fueling | :departing
  @type t :: %__MODULE__{
          id: pos_integer(),
          fuel_kg: number(),
          due_at: integer() | nil,
          requested_at: integer() | nil,
          hangar_id: 1..6 | nil,
          dry_mass_kg: pos_integer(),
          payload: Loom.Payload.t() | nil,
          directive: Loom.Directive.t() | nil,
          deliveries: non_neg_integer(),
          picked_at: integer() | nil,
          delivered_at: integer() | nil,
          phase: phase()
        }

  @spec mass_kg(t()) :: number()
  def mass_kg(s), do: s.dry_mass_kg + s.fuel_kg + Loom.Post.cargo_kg(s)

  @doc "Kilograms required to fill this Skiff to its 200 kg capacity."
  @spec required_kg(t()) :: number()
  def required_kg(skiff), do: Loom.Propellant.kg(200_000 - Loom.Propellant.grams(skiff.fuel_kg))

  @doc "Model the completed mail run before the next call to Argosy."
  @spec return_from_route(t(), integer()) :: t()
  def return_from_route(skiff, at) do
    burn_kg = 30 + 10 * skiff.id
    %{skiff | phase: :waiting, requested_at: at, due_at: nil, fuel_kg: skiff.fuel_kg - burn_kg}
  end
end
