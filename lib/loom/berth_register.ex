defmodule Loom.BerthRegister do
  @moduledoc "Argosy's six lanes. An assigned Skiff holds its lane until departure clears."
  alias Loom.Skiff

  @doc "List radio requests in arrival order. The lower hull number breaks a tie."
  @spec queue([Skiff.t()]) :: [Skiff.t()]
  def queue(skiffs) do
    skiffs |> Enum.filter(&(&1.phase == :waiting)) |> Enum.sort_by(&{&1.requested_at, &1.id})
  end

  @doc "Choose a free lane only if the gauge covers this request and all outstanding promises."
  @spec clearance([Skiff.t()], Skiff.t(), non_neg_integer()) ::
          {:ok, 1..6} | {:error, :occupied | :insufficient_fuel}
  def clearance(skiffs, request, gauge_kg) do
    occupied = MapSet.new(skiffs, & &1.hangar_id)

    lanes =
      case request.last_bay do
        nil -> 1..6
        h -> Enum.sort_by(1..6, fn n -> {div(n - 1, 3) != div(h - 1, 3), abs(n - h)} end)
      end

    free = Enum.find(lanes, &(not MapSet.member?(occupied, &1)))

    cond do
      is_nil(free) -> {:error, :occupied}
      promised_kg(skiffs) + Skiff.required_kg(request) > gauge_kg -> {:error, :insufficient_fuel}
      true -> {:ok, free}
    end
  end

  @doc "Fuel promised to approaching or docked Skiffs, before the transfer completes."
  @spec promised_kg([Skiff.t()]) :: non_neg_integer()
  def promised_kg(skiffs) do
    for skiff <- skiffs, skiff.phase in [:approaching, :fueling], reduce: 0 do
      kg -> kg + Skiff.required_kg(skiff)
    end
  end
end
