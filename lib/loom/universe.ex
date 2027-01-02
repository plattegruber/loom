defmodule Loom.Universe do
  @moduledoc "Durable simulation state. Vessels, post trays and radio traffic exist independently of the refinery."
  alias Loom.{Argosy, Skiff}
  @enforce_keys [:at, :skiffs, :argosy]
  defstruct [
    :at,
    :skiffs,
    :argosy,
    :relief,
    :flight,
    expedition: %{},
    maintenance: %{},
    tanker_clearance: nil,
    fuel_net: nil,
    tankers: %{},
    rim_drones: %{},
    post_a: %{},
    post_b: %{},
    air: %Loom.Radio{},
    radio: []
  ]

  @type t :: %__MODULE__{
          at: integer(),
          skiffs: [Skiff.t()],
          argosy: Argosy.t(),
          relief: Loom.RimVisit.t() | nil,
          flight: :flying | {:held, integer()} | nil,
          expedition: map(),
          maintenance: map(),
          tanker_clearance: %Loom.TankerClearance{} | nil,
          fuel_net: %Loom.FuelNet{} | nil,
          tankers: %{optional(1..2) => Loom.Tanker.t()},
          rim_drones: %{optional(pos_integer()) => Loom.RimDrone.t()},
          post_a: map(),
          post_b: map(),
          air: Loom.Radio.t(),
          radio: [map()]
        }

  @doc "Begin a shift with eight returning couriers."
  @spec new(integer()) :: t()
  def new(at) do
    ships = for id <- 1..8, do: put_in(Skiff.new(id).activity.due_at, at)

    %__MODULE__{at: at, skiffs: ships, argosy: Argosy.new(at)}
    |> Loom.Post.dispatch()
    |> Loom.Timetable.advance(at)
  end

  @spec replace(t(), Skiff.t()) :: t()
  def replace(w, %Skiff{} = skiff) do
    %{w | skiffs: Enum.map(w.skiffs, fn old -> if old.id == skiff.id, do: skiff, else: old end)}
  end

  @spec transmit(t(), integer() | nil, String.t(), String.t()) :: t()
  def transmit(w, id, from, text) do
    message = %{at: w.at, skiff_id: id, from: from, text: text}
    %{w | radio: [message | Enum.take(w.radio, 59)]}
  end
end
