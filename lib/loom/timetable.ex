defmodule Loom.Timetable do
  @moduledoc "Deterministic forecast and disconnected test world. Live flight never advances by an ETA."
  alias Loom.{
    Argosy,
    BerthRegister,
    Mass,
    Refinery,
    Refueling,
    Skiff,
    Universe,
    Vehicle
  }

  import Loom.Universe, only: [transmit: 4, replace: 2]
  import Loom.Argosy, only: [assign_hangars: 1]

  @doc "Process every deadline up to a Unix second. Repeating or rewinding the target is harmless."
  @spec advance(Universe.t(), integer()) :: Universe.t()
  def advance(world, target) do
    case next_deadline(world) do
      at when is_integer(at) and at <= target ->
        due = Enum.filter(world.skiffs, &(&1.activity.due_at == at))
        callers = for s <- due, s.activity.phase == :on_route, do: s.id

        due
        |> Enum.sort_by(& &1.id)
        |> Enum.reduce(%{world | at: max(world.at, at)}, &arrive/2)
        |> Refinery.advance(at)
        |> assign_hangars()
        |> acknowledge_waiting(callers)
        |> advance(target)

      _ ->
        world
    end
  end

  @doc "Earliest pending transition, or nil when all vessels are waiting for supply."
  @spec next_deadline(Universe.t()) :: integer() | nil
  def next_deadline(world) do
    [Refinery.deadline(world) | Enum.map(world.skiffs, & &1.activity.due_at)]
    |> Enum.reject(&is_nil/1)
    |> Enum.min(fn -> nil end)
  end

  defp arrive(%{activity: %{phase: :on_route}} = skiff, world) do
    # Synthetic demand is confined to the timetable. Live ships use their actual meters.
    cost = Mass.kg(30 + 10 * skiff.id)
    left = Vehicle.fuel(skiff.vehicle)
    waiting = Skiff.with_fuel(skiff, Mass.subtract(left, Mass.lesser(left, cost)))
    waiting = %{waiting | activity: Refueling.request(world.at)}

    world
    |> replace(waiting)
    |> transmit(
      skiff.id,
      "Skiff #{skiff.id}",
      "Requesting #{Mass.to_kg(Vehicle.fuel_needed(waiting.vehicle))} kg. Standing by."
    )
  end

  defp arrive(%{activity: %{phase: :approaching}} = skiff, world) do
    connected = Refueling.connect(skiff.activity, world.at)

    docked = %{
      skiff
      | activity: %{
          connected
          | due_at:
              world.at +
                max(
                  1,
                  Loom.Pump.seconds(Loom.Propellant.pump(), Vehicle.fuel_needed(skiff.vehicle))
                )
        }
    }

    world
    |> replace(docked)
    |> transmit(
      skiff.id,
      "Skiff #{skiff.id}",
      "Docked at H#{Skiff.berth(skiff)}. Line connected."
    )
  end

  defp arrive(%{activity: %{phase: :fueling}} = skiff, world) do
    amount = Vehicle.fuel_needed(skiff.vehicle)
    kg = Mass.to_kg(amount)
    leaving = Refueling.record(skiff.activity, amount, world.at, true)

    full = %{
      skiff
      | vehicle: Vehicle.refuel(skiff.vehicle, amount),
        activity: %{leaving | due_at: world.at + 10}
    }

    world
    |> Argosy.dispense(amount, world.at)
    |> replace(full)
    |> transmit(skiff.id, "Watch", "Skiff #{skiff.id}, #{kg} kg transferred. Clear to depart.")
  end

  defp arrive(%{activity: %{phase: :departing}} = skiff, world) do
    # Forecast movements cannot teach the actual pilot a new preference.
    away = %{skiff | activity: %Loom.MailRun{due_at: world.at + 24 + skiff.id}}

    update_in(world.argosy.departures, &(&1 + 1))
    |> replace(away)
    |> transmit(
      skiff.id,
      "Skiff #{skiff.id}",
      "Clear of H#{Skiff.berth(skiff)}. Resuming mail run."
    )
  end

  defp acknowledge_waiting(world, callers) do
    world.skiffs
    |> BerthRegister.queue()
    |> Enum.filter(&(&1.id in callers))
    |> Enum.reduce(world, fn caller, current ->
      transmit(
        current,
        caller.id,
        "Watch",
        "Skiff #{caller.id}, hold outside the lanes. You are in the queue."
      )
    end)
  end
end
