defmodule Loom.BerthRegister do
  @moduledoc "Argosy's six lanes. A reservation lasts until physical clearance."
  alias Loom.Skiff
  @type customer :: Skiff.t() | %{optional(atom()) => term(), id: :dredger | String.t()}
  def customers(w), do: w.skiffs ++ Loom.Service.customer(w) ++ Loom.Maintenance.customers(w)
  def required(%{id: :dredger} = s), do: s.order_kg
  def required(%{id: key} = s) when is_binary(key), do: s.order_kg
  def required(s), do: Skiff.required_kg(s)

  @doc "List radio requests in arrival order. The lower hull number breaks a tie."
  @spec queue([customer()]) :: [customer()]
  def queue(skiffs) do
    skiffs |> Enum.filter(&(&1.phase == :waiting)) |> Enum.sort_by(&{&1.requested_at, &1.id})
  end

  @doc "Choose a free lane only if the gauge covers this request and all outstanding promises."
  @spec clearance([customer()], customer(), number()) ::
          {:ok, 1..6} | {:error, :occupied | :insufficient_fuel}
  def clearance(skiffs, request, gauge_kg) do
    occupied = MapSet.new(skiffs, & &1.hangar_id)

    lanes =
      case request.last_bay do
        _ when request.id == :dredger -> [3]
        _ when is_binary(request.id) -> [Loom.Maintenance.bay(request.id)]
        nil -> 1..6
        h -> Enum.sort_by(1..6, fn n -> {div(n - 1, 3) != div(h - 1, 3), abs(n - h)} end)
      end

    free = Enum.find(lanes, &(not MapSet.member?(occupied, &1)))

    cond do
      is_nil(free) -> {:error, :occupied}
      promised_kg(skiffs) + required(request) > gauge_kg -> {:error, :insufficient_fuel}
      true -> {:ok, free}
    end
  end

  @doc "Fuel promised to approaching or docked customers, before the transfer completes."
  @spec promised_kg([customer()]) :: number()
  def promised_kg(skiffs) do
    for skiff <- skiffs, skiff.phase in [:approaching, :fueling], reduce: 0 do
      kg -> kg + required(skiff)
    end
  end
end
