defmodule Loom.Payload do
  @moduledoc "A sealed parcel. Custody is the container holding this record."
  @derive Jason.Encoder
  @enforce_keys [:id, :mass_kg]
  defstruct [:id, :mass_kg]
  @type t :: %__MODULE__{id: String.t(), mass_kg: pos_integer()}
end
