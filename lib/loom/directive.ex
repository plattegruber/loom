defmodule Loom.Directive do
  @moduledoc "The courier's instructions. Only the dispatch desk needs the sender's reason."
  @derive Jason.Encoder
  @enforce_keys [:id, :payload_id, :pickup, :destination]
  defstruct [:id, :payload_id, :pickup, :destination]

  @type t :: %__MODULE__{
          id: String.t(),
          payload_id: String.t(),
          pickup: String.t(),
          destination: String.t()
        }
end
