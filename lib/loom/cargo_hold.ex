defmodule Loom.CargoHold do
  @moduledoc "One physical parcel slot. An assignment alone adds no mass."
  defstruct [:payload]
  @type t :: %__MODULE__{payload: Loom.Payload.t() | nil}
  @spec mass(t()) :: Loom.Mass.t()
  def mass(%__MODULE__{payload: nil}), do: Loom.Mass.grams(0)
  def mass(%__MODULE__{payload: p}), do: p.mass
end
