defmodule Loom.Propellant do
  @moduledoc """
  Live watch rules. All stock movements are rounded to grams. A ship's cumulative
  meter is checkpointed alongside its pose, so replaying a sample costs nothing.
  """
  alias Loom.{Argosy, Mass, Pump, Refueling, Skiff, Vehicle}
  @rate 2
  @spec pump() :: Pump.t()
  def pump, do: Pump.new(Mass.kg(@rate))
  @spec rate() :: pos_integer()
  def rate, do: @rate
  @spec low() :: pos_integer()
  def low, do: Mass.to_kg(Skiff.reserve())

  @spec kg(non_neg_integer()) :: number()
  def kg(g), do: g |> Mass.grams() |> Mass.to_kg()
  @spec grams(number()) :: non_neg_integer()
  def grams(n), do: n |> Mass.kg() |> Mass.to_grams()

  @spec label(number()) :: String.t()
  def label(n),
    do:
      :erlang.float_to_binary(n * 1.0, decimals: 2)
      |> String.trim_trailing("0")
      |> String.trim_trailing(".")

  # New worlds and older snapshots can have timed movements. Only confirmed
  # pump connections are eligible for catch-up. A deadline cannot move a ship.
  @spec advance(Loom.Universe.t(), integer()) :: Loom.Universe.t()
  def advance(w, t) do
    w = Loom.Flight.hold(w)

    Enum.reduce(w.skiffs, w, fn
      %{activity: %Refueling{phase: :fueling}} = s, acc -> pump(acc, s, t)
      _, acc -> acc
    end)
    |> Loom.Service.pump(t)
    |> decide(t)
  end

  defp pump(w, s, t) do
    visit = s.activity

    stamp =
      visit.transfer.pump_at ||
        visit.due_at - Pump.seconds(pump(), Vehicle.fuel_needed(s.vehicle))

    if t <= stamp do
      w
    else
      shortage = Vehicle.fuel_needed(s.vehicle)

      amount = Pump.amount(pump(), t - stamp, shortage, w.argosy.tank.contents.remaining)
      done = amount == shortage
      at = if done, do: stamp + Pump.seconds(pump(), amount), else: t
      updated = Refueling.record(visit, amount, t, done)
      vehicle = Vehicle.refuel(s.vehicle, amount)
      debit = Argosy.dispense(w, amount, at)

      due =
        if not done and Loom.Tank.stock_kg(debit.argosy.tank) > 0,
          do: t + Pump.seconds(pump(), Vehicle.fuel_needed(vehicle))

      result =
        Loom.Universe.replace(debit, %{s | vehicle: vehicle, activity: %{updated | due_at: due}})

      if done,
        do:
          Loom.Universe.transmit(
            result,
            s.id,
            "Watch",
            "Skiff #{s.id}, #{label(Mass.to_kg(updated.transfer.loaded))} kg transferred. Clear to depart."
          ),
        else: result
    end
  end

  @spec meter(Loom.Universe.t(), map(), integer()) :: Loom.Universe.t()
  def meter(w, readings, t) do
    ships =
      Enum.map(w.skiffs, fn s ->
        case readings[s.id] do
          g when is_integer(g) and g >= 0 ->
            %{s | vehicle: Vehicle.meter(s.vehicle, Mass.grams(g))}

          _ ->
            s
        end
      end)

    decide(%{w | skiffs: ships}, t)
  end

  # Collect the pilots' requests before Argosy allocates any lanes.
  defp decide(w, t) do
    due = Enum.filter(w.skiffs, &(Skiff.next_action(&1) == {:request_fuel, :low_reserve}))

    if due == [] do
      w
    else
      Enum.reduce(due, %{w | at: t}, fn s, acc ->
        acc
        |> Loom.Universe.replace(%{s | activity: Refueling.request(t)})
        |> Loom.Universe.transmit(
          s.id,
          "Skiff #{s.id}",
          "Low propellant. Requesting #{label(Mass.to_kg(Vehicle.fuel_needed(s.vehicle)))} kg."
        )
      end)
      |> Argosy.assign_hangars()
      |> Loom.Flight.hold()
    end
  end

  def test_low(w, id, t) do
    case Enum.find(
           w.skiffs,
           &(&1.id == id and not Mass.at_most?(Vehicle.fuel(&1.vehicle), Mass.kg(5)))
         ) do
      %{activity: %Loom.MailRun{}} = s ->
        next =
          %{w | at: t}
          |> Loom.Universe.replace(Skiff.with_fuel(s, Mass.kg(5)))
          |> Loom.Universe.transmit(
            id,
            "Watch",
            "Test · Skiff #{id} set to 5 kg. No fuel transferred."
          )

        {:ok, decide(next, t)}

      _ ->
        :hold
    end
  end

  def contact(w, ship, t) do
    needed = Vehicle.fuel_needed(ship.vehicle)

    visit = Refueling.connect(ship.activity, t)
    s = %{ship | activity: %{visit | due_at: t + Pump.seconds(pump(), needed)}}

    %{w | at: t}
    |> Loom.Universe.replace(s)
    |> Loom.Universe.transmit(
      s.id,
      "Skiff #{s.id}",
      "Docked at H#{Skiff.berth(s)}. Line connected at #{@rate} kg/s."
    )
  end
end
