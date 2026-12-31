defmodule Loom.Payload do
  @moduledoc "A sealed parcel. Custody is the container holding this record."
  @enforce_keys [:id, :mass]
  defstruct [:id, :mass]
  @type t :: %__MODULE__{id: String.t(), mass: Loom.Mass.t()}
end
