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
  @typep visit(state, berth, connection) :: %__MODULE__{
           due_at: integer() | nil,
           request: Request.t(),
           phase: state,
           reservation: berth,
           transfer: connection
         }
  @type waiting :: visit(:waiting, nil, nil)
  @type approaching :: visit(:approaching, Reservation.t(), nil)
  @type fueling :: visit(:fueling, Reservation.t(), Transfer.t())
  @type departing :: visit(:departing, Reservation.t(), Transfer.t())
  @type t :: waiting() | approaching() | fueling() | departing()

  @spec request(integer()) :: waiting()
  def request(t) when is_integer(t),
    do: %__MODULE__{request: %Request{requested_at: t}, phase: :waiting}

  @spec reserve(waiting(), 1..6) :: approaching()
  def reserve(
        %__MODULE__{phase: :waiting, request: %Request{}, reservation: nil, transfer: nil} =
          visit,
        h
      )
      when h in 1..6,
      do: %{visit | phase: :approaching, reservation: %Reservation{hangar_id: h}}

  @spec connect(approaching(), integer() | nil) :: fueling()
  def connect(
        %__MODULE__{phase: :approaching, reservation: %Reservation{}, transfer: nil} = visit,
        t
      )
      when is_integer(t) or is_nil(t),
      do: %{visit | phase: :fueling, transfer: %Transfer{pump_at: t, loaded: Mass.grams(0)}}

  @spec record(fueling(), Mass.t(), integer() | nil, true) :: departing()
  @spec record(fueling(), Mass.t(), integer() | nil, false) :: fueling()
  def record(
        %__MODULE__{phase: :fueling, reservation: %Reservation{}, transfer: %Transfer{}} = visit,
        amount,
        t,
        done
      )
      when (is_integer(t) or is_nil(t)) and is_boolean(done) do
    loaded = Mass.add(visit.transfer.loaded, amount)

    %{
      visit
      | phase: if(done, do: :departing, else: :fueling),
        transfer: %Transfer{loaded: loaded, pump_at: if(!done, do: t)}
    }
  end
end
