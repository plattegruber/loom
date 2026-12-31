defmodule Loom.Propellant do
  @moduledoc """
  Live watch rules. All stock movements are rounded to grams. A ship's cumulative
  meter is checkpointed alongside its pose, so replaying a sample costs nothing.
  """
  alias Loom.{Argosy, Skiff, Tank}
  @rate 2
  def rate, do: @rate
  def low, do: 90

  def kg(g) when rem(g, 1000) == 0, do: div(g, 1000)
  def kg(g), do: g / 1000
  def grams(n), do: round(n * 1000)

  def label(n),
    do:
      :erlang.float_to_binary(n * 1.0, decimals: 2)
      |> String.trim_trailing("0")
      |> String.trim_trailing(".")

  # New worlds and older snapshots can have timed movements. Only confirmed
  # pump connections are eligible for catch-up. A deadline cannot move a ship.
  def advance(w, t) do
    ships =
      Enum.map(w.skiffs, fn
        %{phase: :fueling} = s ->
          stamp = s.pump_at || s.due_at - ceil(Skiff.required_kg(s) / @rate)
          %{s | pump_at: stamp}

        s ->
          %{s | due_at: nil}
      end)

    Enum.reduce(ships, %{w | skiffs: ships}, fn
      %{phase: :fueling} = s, acc -> pump(acc, s, t)
      _, acc -> acc
    end)
    |> Loom.Service.pump(t)
    |> decide(t)
  end

  defp pump(w, s, t) when t <= s.pump_at, do: w

  defp pump(w, s, t) do
    missing = 200_000 - grams(s.fuel_kg)
    stock = grams(w.tank.fuel_kg)
    amount = Enum.min([missing, stock, (t - s.pump_at) * @rate * 1000])
    left = missing - amount
    done = left == 0
    stamp = if done, do: s.pump_at + ceil(amount / (@rate * 1000)), else: t
    total = s.loaded_g + amount

    next = %{
      s
      | fuel_kg: kg(200_000 - left),
        pump_at: if(done, do: nil, else: t),
        loaded_g: total,
        phase: if(done, do: :departing, else: :fueling),
        due_at: if(left > 0 and stock > amount, do: t + ceil(left / (@rate * 1000)))
    }

    tank = %{w.tank | fuel_kg: kg(stock - amount)}

    result =
      %{
        w
        | at: max(w.at, stamp),
          tank: tank,
          gauge: Tank.read_gauge(tank, stamp),
          delivered_kg: kg(grams(w.delivered_kg) + amount)
      }
      |> Argosy.replace(next)

    if done do
      Argosy.transmit(
        result,
        s.id,
        "Watch",
        "Skiff #{s.id}, #{label(kg(total))} kg transferred. Clear to depart."
      )
    else
      result
    end
  end

  def meter(w, readings, t) do
    ships =
      Enum.map(w.skiffs, fn s ->
        g = Map.get(readings, s.id, s.burned_g)

        if is_integer(g) and g > s.burned_g do
          delta = g - s.burned_g
          %{s | burned_g: g, fuel_kg: kg(max(0, grams(s.fuel_kg) - delta))}
        else
          s
        end
      end)

    decide(%{w | skiffs: ships}, t)
  end

  # Only an unassigned ship can accept a new task. Requests stay latched
  # through queueing, physical approach, pumping, and departure.
  defp decide(w, t) do
    due = Enum.filter(w.skiffs, &(&1.phase == :on_route and &1.fuel_kg <= low()))

    if due == [] do
      w
    else
      Enum.reduce(due, %{w | at: t}, fn s, acc ->
        acc
        |> Argosy.replace(%{s | phase: :waiting, requested_at: t, due_at: nil})
        |> Argosy.transmit(
          s.id,
          "Skiff #{s.id}",
          "Low propellant. Requesting #{label(Skiff.required_kg(s))} kg."
        )
      end)
      |> Argosy.assign_hangars()
      |> Loom.Flight.hold()
    end
  end

  def test_low(w, id, t) do
    case Enum.find(w.skiffs, &(&1.id == id)) do
      %{phase: :on_route, fuel_kg: n} = s when n > 5 ->
        next =
          %{w | at: t}
          |> Argosy.replace(%{s | fuel_kg: 5})
          |> Argosy.transmit(id, "Watch", "Test · Skiff #{id} set to 5 kg. No fuel transferred.")

        {:ok, decide(next, t)}

      _ ->
        :hold
    end
  end

  def contact(w, ship, t) do
    needed = grams(Skiff.required_kg(ship))

    s = %{
      ship
      | phase: :fueling,
        pump_at: t,
        loaded_g: 0,
        due_at: t + ceil(needed / (@rate * 1000))
    }

    %{w | at: t}
    |> Argosy.replace(s)
    |> Argosy.transmit(
      s.id,
      "Skiff #{s.id}",
      "Docked at H#{s.hangar_id}. Line connected at #{@rate} kg/s."
    )
  end
end
