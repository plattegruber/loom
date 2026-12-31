defmodule Loom.Refueling do
  @moduledoc "One service visit. Only a physical lane-clear report releases a live reservation."
  alias Loom.Mass

  defmodule Request do
    @moduledoc "Arrival in Argosy's queue."
    @enforce_keys [:requested_at]
    defstruct [:requested_at]
    @type t :: %__MODULE__{requested_at: integer()}
  end

  defmodule Reservation do
    @moduledoc "The lane committed by Argosy for this visit."
    @enforce_keys [:hangar_id]
    defstruct [:hangar_id]
    @type t :: %__MODULE__{hangar_id: 1..6}
  end

  defmodule Transfer do
    @moduledoc "Mass loaded this visit and last accounted pump second."
    @enforce_keys [:loaded]
    defstruct [:loaded, :pump_at]
    @type t :: %__MODULE__{loaded: Loom.Mass.t(), pump_at: integer() | nil}
  end

  @enforce_keys [:request, :phase]
  defstruct [:request, :phase, :reservation, :transfer, :due_at]
  @type phase :: :waiting | :approaching | :fueling | :departing
  @type t :: %__MODULE__{
          due_at: integer() | nil,
          request: Request.t(),
          phase: phase(),
          reservation: Reservation.t() | nil,
          transfer: Transfer.t() | nil
        }

  @spec request(integer()) :: t()
  def request(t) when is_integer(t),
    do: %__MODULE__{request: %Request{requested_at: t}, phase: :waiting}

  @spec reserve(t(), 1..6) :: t()
  def reserve(%__MODULE__{phase: :waiting} = visit, h) when h in 1..6,
    do: %{visit | phase: :approaching, reservation: %Reservation{hangar_id: h}}

  @spec connect(t(), integer() | nil) :: t()
  def connect(%__MODULE__{phase: :approaching} = visit, t),
    do: %{visit | phase: :fueling, transfer: %Transfer{pump_at: t, loaded: Mass.grams(0)}}

  @spec record(t(), Mass.t(), integer() | nil, boolean()) :: t()
  def record(%__MODULE__{phase: :fueling} = visit, amount, t, done) do
    loaded = Mass.add(visit.transfer.loaded, amount)

    %{
      visit
      | phase: if(done, do: :departing, else: :fueling),
        transfer: %Transfer{loaded: loaded, pump_at: if(!done, do: t)}
    }
  end
end
