defmodule Loom.Delivery do
  @moduledoc "The current courier job survives interruptions. The directive carries no motive."
  @enforce_keys [:directive]
  defstruct [:directive, :picked_at]
  @type t :: %__MODULE__{directive: Loom.Directive.t(), picked_at: integer() | nil}

  defmodule Receipt do
    @moduledoc "Latest completed job. Older watches can lack the original pickup time."
    @enforce_keys [:payload_id, :delivered_at]
    defstruct [:payload_id, :picked_at, :delivered_at]

    @type t :: %__MODULE__{
            payload_id: String.t(),
            picked_at: integer() | nil,
            delivered_at: integer()
          }
  end
end
