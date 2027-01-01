defmodule Loom.QuayRadio do
  @moduledoc "The Skiff requests service. Argosy owns the offer. Readback authorizes the approach."
  alias Loom.{Argosy, Radio, Refueling, Universe}
  alias Loom.Radio.Receiver

  @spec request(Universe.t(), Loom.Skiff.t(), integer()) :: Universe.t()
  def request(w, s, t) do
    w |> Universe.replace(%{s | activity: Refueling.request(t)}) |> say(:request, s.id, nil, t)
  end

  @spec offer(Universe.t(), pos_integer(), 1..6) :: Universe.t()
  def offer(w, id, lane), do: say(w, :clearance, id, lane, w.at)

  @doc "A returning drone calls only once it has a measured link to the quay."
  @spec hail_drones(Universe.t()) :: Universe.t()
  def hail_drones(w) do
    Enum.reduce(Enum.sort(Map.keys(w.rim_drones)), w, fn id, acc ->
      drone = acc.rim_drones[id]

      if drone.state == :seeking and id in Map.get(acc.air.links, 0, []) and
           0 in Map.get(acc.air.links, id, []) do
        updated = %{drone | state: :calling, requested_at: acc.at}
        put_in(acc.rim_drones[id], updated) |> say(:request, id, nil, acc.at)
      else
        acc
      end
    end)
  end

  defp say(w, kind, id, lane, at) do
    roster = Enum.map(w.skiffs, & &1.id) ++ Enum.sort(Map.keys(w.rim_drones))
    %{w | air: Radio.speak(w.air, kind, id, lane, at, roster)}
  end

  @doc "Consume whole utterances in time order, even across a restart. Equal-time calls compete together."
  @spec advance(Universe.t(), integer()) :: Universe.t()
  def advance(w, now) do
    case Radio.take_due(w.air, now) do
      :idle ->
        w

      {at, batch, air} ->
        heard =
          Enum.reduce(batch, %{w | air: air, at: max(at, w.at)}, &receive_message(&1, &2, at))

        callers = for tx <- batch, tx.kind == :request, do: tx.ship

        next =
          if callers == [] do
            heard
          else
            reserved = Argosy.assign_hangars(%{heard | at: at})

            Enum.reduce(Enum.sort(callers), %{reserved | at: heard.at}, fn id, acc ->
              if Radio.commitment(acc.air, id) == nil,
                do: say(acc, :stand_by, id, nil, at),
                else: acc
            end)
          end

        advance(next, now)
    end
  end

  defp receive_message(tx, w, at) do
    receiver = Receiver.tune(Radio.recipient(tx), [Radio.calls(), Radio.tower()])
    :addressed = Radio.receive_at(receiver, tx, at)
    skiff = if not Map.has_key?(w.rim_drones, tx.ship), do: tx.ship
    log = Universe.transmit(%{w | at: at}, skiff, Radio.name(Radio.sender(tx)), Radio.text(tx))
    w = %{log | at: w.at}

    case tx.kind do
      :request ->
        w

      :stand_by ->
        w

      :clearance ->
        say(w, :readback, tx.ship, tx.lane, at)

      :readback when is_map_key(w.rim_drones, tx.ship) ->
        %{state: :calling} = d = w.rim_drones[tx.ship]
        2 = tx.lane

        put_in(w.rim_drones[tx.ship], %{d | state: :approaching})
        |> update_in([Access.key(:air), Access.key(:open)], &List.delete(&1, tx.ship))

      :readback ->
        ship = Enum.find(w.skiffs, &(&1.id == tx.ship))
        inbound = Refueling.reserve(ship.activity, tx.lane)

        %{w | air: %{w.air | open: List.delete(w.air.open, ship.id)}}
        |> Universe.replace(%{ship | activity: inbound})
    end
  end

  @doc "Run the same live request path on a disposable five-ship world. No watch or flight authority."
  @spec drill(integer()) :: Universe.t()
  def drill(t) do
    w = Universe.new(t)

    ships =
      for s <- Enum.take(w.skiffs, 5) do
        Loom.Skiff.with_fuel(%{s | activity: %Loom.MailRun{}}, Loom.Mass.kg(200))
      end

    readings = Map.new(ships, &{&1.id, 115_000})
    Loom.Propellant.meter(%{w | skiffs: ships, radio: []}, readings, t)
  end
end
