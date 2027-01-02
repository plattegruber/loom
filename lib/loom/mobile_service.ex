defmodule Loom.MobileService do
  @moduledoc """
  A carrier has one free-flight corridor. The radio decision and the supplier
  reservation live in the same Watch transaction. A U ticket binds its physical
  evidence to a single pilot, provider and request, even after a reconnect.
  """
  alias Loom.{Argosy, FuelNet, FuelTank, Mass, Propellant, Pump, Radio, Tanker, Universe, Vehicle}

  def observe(w, text), do: observe(w, text, w.at)

  def observe(w, text, t) do
    rows = String.split(text, ";")

    if "B2" in rows do
      w =
        if w.fuel_net,
          do: w,
          else: %{w | fuel_net: FuelNet.new(), tankers: Map.new(1..2, &{&1, Tanker.new(&1)})}

      Enum.reduce(rows, w, fn
        "J," <> receipt, acc ->
          with [id | _] = fields <- String.split(receipt, ",") |> Enum.map(&Integer.parse/1),
               {provider, ""} when provider in 1..2 <- id,
               true <- Enum.all?(fields, &match?({_, ""}, &1)) do
            values = Enum.map(fields, fn {v, _} -> v end)
            s = Tanker.observe(acc.tankers[provider], values)
            {s, paid} = Tanker.settle(s, values, acc.argosy.tank.contents.remaining)
            acc = put_in(acc.tankers[provider], s)
            if Mass.to_grams(paid) > 0, do: Argosy.dispense(acc, paid, t), else: acc
          else
            _ -> acc
          end

        _, acc ->
          acc
      end)
      |> then(fn acc -> if "L1" in rows, do: Loom.TankerClearance.advance(acc, t), else: acc end)
    else
      w
    end
  end

  def order(%{fuel_net: nil}), do: ""

  def order(w) do
    fleet = Enum.map_join(1..2, &(";" <> Tanker.order(w.tankers[&1])))
    n = w.fuel_net
    if mobile?(w, n.id), do: fleet <> ";U,#{n.id},#{n.choice},#{n.ref}", else: fleet
  end

  def active?(%{relief: %{active: id}, fuel_net: %{id: id}}, id) when is_integer(id), do: true
  def active?(_, _), do: false
  def mobile?(w, id), do: active?(w, id) and w.fuel_net.choice in 1..2
  def quoting?(w, id), do: active?(w, id) and is_nil(w.fuel_net.choice)

  def start(%{fuel_net: nil} = w, id, _) do
    Universe.transmit(w, nil, Radio.name(id), "Carrier home at Old Town. Leaving for propellant.")
  end

  def start(w, id, t) do
    %{w | fuel_net: FuelNet.start(w.fuel_net, id, t)}
    |> Universe.transmit(nil, Radio.name(id), "Carrier home. Requesting propellant quotes.")
  end

  def decide(w, t, mount) do
    id = w.relief.active

    if quoting?(w, id) do
      n = FuelNet.advance(w.fuel_net, t, w.rim_drones[id], suppliers(w, mount))
      w = %{w | fuel_net: n}

      case n.choice do
        nil ->
          w

        k ->
          w =
            if k == 0,
              do: w,
              else: update_in(w.rim_drones[id], &%{&1 | state: :approaching, requested_at: t})

          Universe.transmit(
            w,
            nil,
            Radio.name(id),
            "Confirmed #{FuelNet.name(k)} for propellant."
          )
      end
    else
      w
    end
  end

  defp suppliers(w, from) do
    h02_busy = Enum.any?(Loom.BerthRegister.customers(w), &(&1.hangar_id == 2))

    direct = %{
      id: 0,
      available: Argosy.spare_stock(w),
      wait_s: if(h02_busy, do: :unknown, else: 0),
      distance_m: distance(from, [5.73, -210.9695, -0.18]),
      hold_s: 86400
    }

    [
      direct
      | for k <- 1..2 do
          s = w.tankers[k]

          %{
            id: k,
            available:
              if(Loom.TankerClearance.available?(s), do: s.cargo.remaining, else: Mass.grams(0)),
            wait_s: if(Loom.TankerClearance.available?(s), do: 0, else: :unknown),
            distance_m: distance(from, Tanker.station(k)),
            hold_s: 86400
          }
        end
    ]
  end

  defp distance(a, b), do: Enum.zip_with(a, b, fn x, y -> abs(x - y) end) |> Enum.sum() |> ceil()

  def accepts?(w, id, r) do
    cond do
      quoting?(w, id) -> false
      mobile?(w, id) -> r[:provider] == w.fuel_net.choice and r[:ref] == w.fuel_net.ref
      true -> is_nil(r[:provider])
    end
  end

  def service(w, r) do
    k = w.fuel_net.choice
    s = w.tankers[k]
    d = w.rim_drones[r.id]
    [x, y, z] = r.pos
    [a, b, c] = Tanker.station(k)

    case {d.state, r.leg} do
      {phase, 8}
      when phase in [:approaching, :fueling] and s.mode == :parked and
             r.tip <= 2 and r.door == 1000 and r.speed < 2 and abs(x - a) <= 0.002 and
             abs(y - b) <= 0.002 and abs(z - c) <= 0.002 ->
        if phase == :approaching do
          if r.ms == 0 do
            put_in(w.rim_drones[r.id].state, :fueling)
            |> Universe.transmit(nil, FuelNet.name(k), "#{Radio.name(r.id)} connected.")
          else
            w
          end
        else
          pump(w, d, s, div(r.ms, 1000))
        end

      {:departing, leg}
      when leg in 11..15 and (abs(z - c) >= 29.98 or abs(x - a) >= 29.98 or abs(y - b) >= 29.98) ->
        put_in(w.rim_drones[r.id].state, :returning)
        |> update_in([Access.key(:tankers), k], &Tanker.release/1)

      _ ->
        w
    end
  end

  # This counter is cumulative coupled time, independent of wall time.
  # Both tanks and the paid-through second commit together in the snapshot.
  defp pump(w, d, s, seconds) do
    delta = seconds - w.relief.paid_s

    if delta > 0 do
      amount =
        Pump.amount(Propellant.pump(), delta, Vehicle.fuel_needed(d.vehicle), s.cargo.remaining)

      cargo = FuelTank.debit(s.cargo, amount)
      vehicle = Vehicle.refuel(d.vehicle, amount)

      done =
        Mass.to_grams(cargo.remaining) == 0 or Mass.to_grams(Vehicle.fuel_needed(vehicle)) == 0

      w
      |> put_in([Access.key(:tankers), s.id, Access.key(:cargo)], cargo)
      |> put_in([Access.key(:rim_drones), d.id], %{
        d
        | vehicle: vehicle,
          state: if(done, do: :departing, else: :fueling)
      })
      |> put_in([Access.key(:relief), Access.key(:paid_s)], seconds)
    else
      w
    end
  end
end
