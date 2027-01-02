defmodule Loom.FuelNet do
  @moduledoc """
  One relief pilot talks to Argosy, Keel and Fork. The provider samples its
  own stock on hearing a hail. That reply stays in flight until its last word.
  Only the selected provider consults live supply again, on accepting a request.
  A grant authorizes a visit. H02 still controls final approach at the quay.
  """
  alias Loom.{Mass, Pump, Radio, RimDrone, Vehicle}
  alias Loom.Radio.{Call, Receiver}

  @providers [0, 1, 2]
  @retry_s 60
  @couple_s 20
  @release_s 20
  @phases [:idle, :listening, :requesting, :granting, :readback, :waiting, :committed]
  @statuses [:usable, :emergency, :unknown_wait, :short_supply, :expired, :declined]
  @reasons [:idle, :listening, :earliest_ready, :emergency, :no_usable_offer, :declined]
  @kinds [:hail, :offer, :request, :grant, :decline, :readback]
  defstruct id: nil,
            ref: 0,
            air: %Radio{},
            in_flight: %{},
            offers: %{},
            phase: :idle,
            reason: :idle,
            selected: nil,
            choice: nil,
            retry_at: nil

  def new, do: %__MODULE__{}

  def name(0), do: "Argosy H02"
  def name(1), do: "Keel"
  def name(2), do: "Fork"
  def name(id), do: Radio.name(id)

  def start(%{air: %{pending: []} = air, ref: ref}, id, now)
      when id in 8101..8288 and rem(id, 10) in 1..8 do
    air = Radio.survey(air, Map.new([id | @providers], &{&1, nil}))
    net = %__MODULE__{id: id, ref: ref + 1, air: air, phase: :listening, reason: :listening}

    Enum.reduce(@providers, net, fn provider, acc ->
      say(acc, id, provider, :hail, "#{name(provider)}, #{name(id)} requests fuel options.", now)
    end)
  end

  def advance(%{id: id} = net, now, %RimDrone{id: id} = drone, suppliers) do
    case Radio.take_due(net.air, now) do
      :idle ->
        if net.phase == :waiting and now >= net.retry_at, do: start(net, id, now), else: net

      {at, batch, air} ->
        heard = Enum.reduce(batch, %{net | air: air}, &receive_call(&2, &1, suppliers, at))

        next =
          if heard.phase == :listening and heard.air.pending == [],
            do: decide(heard, drone, at),
            else: heard

        advance(next, now, drone, suppliers)
    end
  end

  def advance(net, _, _, _), do: net

  defp receiver(id), do: Receiver.tune(id, [Radio.calls(), Radio.tower()])

  defp say(net, from, to, kind, words, at) do
    channel = if from == net.id, do: Radio.calls(), else: Radio.tower()
    air = Radio.call(net.air, receiver(from), to, channel, net.ref, kind, words, at)
    %{net | air: air}
  end

  defp receive_call(%{ref: ref} = net, %Call{ref: ref} = tx, suppliers, at) do
    :addressed = Radio.receive_at(receiver(tx.to), tx, at)

    case tx.kind do
      :hail ->
        case Enum.find(suppliers, &(&1.id == tx.to)) do
          nil ->
            net

          supplier ->
            offer =
              supplier
              |> Map.take([:id, :available, :wait_s, :distance_m, :hold_s])
              |> Map.put(:at, at)

            net
            |> put_in([Access.key(:in_flight), tx.to], offer)
            |> say(tx.to, net.id, :offer, quote_words(net.id, offer), at)
        end

      :offer ->
        {offer, pending} = Map.pop!(net.in_flight, tx.from)
        heard = Map.put(offer, :heard_at, at)
        %{net | in_flight: pending, offers: Map.put(net.offers, tx.from, heard)}

      :request ->
        offer = Map.fetch!(net.offers, net.selected)
        provider = Enum.find(suppliers, &(&1.id == net.selected))

        if accepts?(provider, offer, at) do
          say(%{net | phase: :granting}, tx.to, net.id, :grant, grant(net.id, tx.to), at)
        else
          words = "#{name(net.id)}, #{name(tx.to)} unable to hold that offer."
          say(net, tx.to, net.id, :decline, words, at)
        end

      :grant ->
        say(%{net | phase: :readback}, net.id, tx.from, :readback, readback(net.id, tx.from), at)

      :readback ->
        %{net | phase: :committed, choice: net.selected}

      :decline ->
        net
        |> put_in([Access.key(:offers), tx.from, :status], :declined)
        |> wait(:declined, at)
    end
  end

  defp quote_words(id, offer) do
    wait = if offer.wait_s == :unknown, do: "wait unknown", else: "wait #{offer.wait_s} seconds"

    "#{name(id)}, #{name(offer.id)} at #{offer.distance_m} metres, " <>
      "#{Mass.to_kg(offer.available)} kilograms available, #{wait}, holding #{offer.hold_s} seconds."
  end

  defp request(id, offer),
    do:
      "#{name(offer.id)}, #{name(id)} requests a fill. Estimate #{Mass.to_kg(offer.amount)} kilograms."

  defp grant(id, provider), do: "#{name(id)}, #{name(provider)} grants service. Confirm."
  defp readback(id, provider), do: "#{name(provider)} confirmed, #{name(id)}."

  defp wait(net, reason, at),
    do: %{net | phase: :waiting, reason: reason, retry_at: at + @retry_s, selected: nil}

  # The choice function only receives the pilot's local data and completed replies.
  defp decide(net, drone, at) do
    offers = Map.new(net.offers, fn {id, q} -> {id, assess(q, drone, at)} end)
    net = %{net | offers: offers}
    candidates = for {_, q} <- offers, q.status in [:usable, :emergency], do: q

    case Enum.min_by(candidates, &{&1.status == :emergency, &1.ready_at, &1.burn_g, &1.id}, fn ->
           nil
         end) do
      nil ->
        wait(net, :no_usable_offer, at)

      offer ->
        reason = if offer.status == :emergency, do: :emergency, else: :earliest_ready
        net = %{net | phase: :requesting, selected: offer.id, reason: reason}
        say(net, net.id, offer.id, :request, request(net.id, offer), at)
    end
  end

  # At a nominal 3.2 m/s the 145.068 km H02 leg takes about 12.6 h.
  # These are planning allowances. Only engine receipts debit actual fuel.
  defp assess(q, d, at) do
    speed_cm_s = if q.id == 0, do: 320, else: 195
    leg_s = div(q.distance_m * 100 + speed_cm_s - 1, speed_cm_s)
    burn = if q.id == 0, do: Mass.kg(30.6), else: Mass.kg(14)
    fuel = Vehicle.fuel(d.vehicle)
    arrival = Mass.subtract(fuel, Mass.lesser(fuel, burn))
    need = Mass.subtract(d.vehicle.tank.capacity, arrival)
    amount = Mass.lesser(need, q.available)
    loaded = Mass.add(arrival, amount)
    remaining = Mass.subtract(loaded, Mass.lesser(loaded, burn))
    target = Mass.add(d.next_cost || duty(d.id), RimDrone.reserve())
    q = Map.merge(q, %{amount: amount, remaining: remaining, burn_g: Mass.to_grams(burn) * 2})
    words = [request(d.id, q), grant(d.id, q.id), readback(d.id, q.id)]
    depart = at + Enum.sum_by(words, &Radio.duration/1)
    service = @couple_s + Pump.seconds(Pump.standard(), amount) + @release_s
    release = if is_integer(q.wait_s), do: max(depart + leg_s, q.at + q.wait_s) + service

    status =
      cond do
        q.wait_s == :unknown -> :unknown_wait
        release > q.at + q.hold_s -> :expired
        not Mass.at_most?(target, remaining) -> :short_supply
        q.id == 0 and amount != need -> :short_supply
        not Mass.at_most?(burn, fuel) -> :emergency
        true -> :usable
      end

    Map.merge(q, %{status: status, ready_at: release && release + leg_s, release_at: release})
  end

  defp duty(id) when id in 8171..8178, do: RimDrone.allowance(:magnet)
  defp duty(id) when id in 8131..8138, do: RimDrone.allowance(14)
  defp duty(_), do: RimDrone.allowance(nil)

  defp accepts?(nil, _, _), do: false

  defp accepts?(provider, offer, at) do
    provider.distance_m == offer.distance_m and is_integer(provider.wait_s) and
      provider.wait_s <= offer.wait_s and
      at + provider.hold_s >= offer.release_at and Mass.at_most?(offer.amount, provider.available)
  end

  @doc "Mission Control sees heard offers and completed calls, excluding queued speech."
  def report(net, now) do
    offers =
      for {id, q} <- Enum.sort(net.offers) do
        Map.merge(encode_offer(q), %{name: name(id), age_s: max(now - q.heard_at, 0)})
      end

    calls =
      for tx <- net.air.history do
        %{
          from: name(tx.from),
          to: name(tx.to),
          at: tx.finish,
          kind: tx.kind,
          words: tx.words,
          ref: tx.ref
        }
      end

    Map.merge(summary(net), %{offers: offers, calls: calls})
  end

  defp summary(net),
    do: Map.take(net, [:id, :ref, :phase, :choice, :selected, :reason, :retry_at])

  def encode(net) do
    Map.merge(summary(net), %{
      air: Map.take(net.air, [:seq, :pending, :history]),
      offers: Enum.map(Map.values(net.offers), &encode_offer/1),
      in_flight: Enum.map(Map.values(net.in_flight), &encode_offer/1)
    })
  end

  defp encode_offer(q) do
    Map.merge(Map.take(q, [:id, :at, :distance_m, :wait_s, :hold_s, :release_at, :burn_g]), %{
      available_g: Mass.to_grams(q.available),
      amount_g: q[:amount] && Mass.to_grams(q.amount),
      remaining_g: q[:remaining] && Mass.to_grams(q.remaining),
      heard_at: q[:heard_at],
      ready_at: q[:ready_at],
      status: q[:status]
    })
  end

  def restore(nil), do: new()

  def restore(row) do
    id = row["id"]
    ref = row["ref"]
    a = row["air"]
    true = is_integer(ref) and ref >= 0 and is_integer(a["seq"]) and a["seq"] >= 0
    true = length(a["pending"]) <= 3 and length(a["history"]) <= 60

    air = %Radio{
      seq: a["seq"],
      pending: Enum.map(a["pending"], &decode_call/1),
      history: Enum.map(a["history"], &decode_call/1)
    }

    air = if id, do: Radio.survey(air, Map.new([id | @providers], &{&1, nil})), else: air

    net = %__MODULE__{
      id: id,
      ref: ref,
      air: air,
      offers: decode_offers(row["offers"]),
      in_flight: decode_offers(row["in_flight"]),
      phase: known(row["phase"], @phases),
      reason: known(row["reason"], @reasons),
      selected: row["selected"],
      choice: row["choice"],
      retry_at: row["retry_at"]
    }

    checked(net)
  end

  defp known(value, allowed) do
    Enum.find(allowed, &(to_string(&1) == value)) || raise ArgumentError, "invalid fuel net entry"
  end

  defp decode_offers(rows) when length(rows) <= 3 do
    Map.new(rows, fn q ->
      wait = if q["wait_s"] == "unknown", do: :unknown, else: q["wait_s"]

      true =
        q["id"] in @providers and is_integer(q["at"]) and is_integer(q["distance_m"]) and
          q["distance_m"] > 0 and is_integer(q["hold_s"]) and q["hold_s"] > 0 and
          (wait == :unknown or (is_integer(wait) and wait >= 0))

      offer = %{
        id: q["id"],
        at: q["at"],
        available: Mass.grams(q["available_g"]),
        wait_s: wait,
        distance_m: q["distance_m"],
        hold_s: q["hold_s"]
      }

      offer = if q["heard_at"], do: Map.put(offer, :heard_at, q["heard_at"]), else: offer

      if q["status"] do
        {offer.id,
         Map.merge(offer, %{
           status: known(q["status"], @statuses),
           amount: Mass.grams(q["amount_g"]),
           remaining: Mass.grams(q["remaining_g"]),
           release_at: q["release_at"],
           ready_at: q["ready_at"],
           burn_g: q["burn_g"]
         })}
      else
        {offer.id, offer}
      end
    end)
  end

  defp decode_call(row) do
    kind = known(row["kind"], @kinds)
    channel = if kind in [:hail, :request, :readback], do: Radio.calls(), else: Radio.tower()

    true =
      row["channel"]["khz"] == channel.khz and is_integer(row["seq"]) and row["seq"] > 0 and
        is_integer(row["ref"]) and row["ref"] > 0 and row["to"] in row["listeners"] and
        is_integer(row["start"]) and row["finish"] == row["start"] + Radio.duration(row["words"])

    %Call{
      from: row["from"],
      to: row["to"],
      ref: row["ref"],
      words: row["words"],
      kind: kind,
      channel: channel,
      listeners: row["listeners"],
      seq: row["seq"],
      start: row["start"],
      finish: row["finish"]
    }
  end

  defp checked(%{phase: :idle} = net) do
    true = net == new()
    net
  end

  defp checked(net) do
    true = net.id in 8101..8288 and rem(net.id, 10) in 1..8 and net.ref > 0

    true =
      Enum.all?(net.air.pending, &(&1.ref == net.ref and &1.listeners == net.air.links[&1.from]))

    true = Enum.all?(net.offers, fn {_, q} -> is_integer(q.heard_at) and q.heard_at >= q.at end)
    true = is_integer(net.retry_at) == (net.phase == :waiting)
    true = if net.phase == :committed, do: net.choice == net.selected, else: is_nil(net.choice)

    if net.phase in [:committed, :requesting, :granting, :readback] do
      true =
        net.selected in @providers and net.offers[net.selected].status in [:usable, :emergency]
    else
      true = is_nil(net.selected)
    end

    case {net.phase, net.air.pending} do
      {:listening, [_ | _] = pending} ->
        true =
          Enum.all?(pending, fn
            %{kind: :hail, from: id, to: p} ->
              id == net.id and p in @providers

            %{kind: :offer, from: p, to: id, words: words} ->
              id == net.id and words == quote_words(id, Map.fetch!(net.in_flight, p))

            _ ->
              false
          end)

      {:requesting, [%{kind: :request, from: d, to: p}]} when d == net.id and p == net.selected ->
        :ok

      {:requesting, [%{kind: :decline, from: p, to: d}]} when d == net.id and p == net.selected ->
        :ok

      {:granting, [%{kind: :grant, from: p, to: d}]} when d == net.id and p == net.selected ->
        :ok

      {:readback, [%{kind: :readback, from: d, to: p}]} when d == net.id and p == net.selected ->
        :ok

      {:waiting, []} ->
        :ok

      {:committed, []} ->
        [%{kind: :readback, ref: ref, from: id, to: p} | _] = net.air.history
        true = ref == net.ref and id == net.id and p == net.choice
    end

    net
  end
end
