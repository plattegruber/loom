defmodule Loom.TankerClearance do
  @moduledoc """
  A tanker calls from the exterior hold. Argosy grants H01 through the
  shared berth register. The order survives radio delivery, physical service
  and withdrawal until the pilot reports clear of the lane.
  """
  alias Loom.{Argosy, BerthRegister, FuelNet, FuelTank, Mass, Radio, Universe, Vehicle}
  alias Loom.Radio.Receiver
  defstruct air: %Radio{}, orders: %{}
  @type t :: %__MODULE__{air: Radio.t(), orders: map()}
  @kinds [:request, :clearance, :readback]

  def available?(s), do: s.mode == :parked and Mass.to_grams(s.cargo.remaining) > 0
  def name("tanker-" <> n), do: FuelNet.name(String.to_integer(n))

  def customers(%{tanker_clearance: %__MODULE__{orders: orders}} = w) do
    for {id, order} <- orders, s = w.tankers[id], s.mode not in [:outbound, :parked] do
      phase =
        case s.mode do
          :returning -> if order.amount, do: :reserved, else: :waiting
          :approaching -> :approaching
          :loading -> :fueling
          :departing -> :departing
        end

      %BerthRegister.Entry{
        kind: :tanker,
        id: "tanker-#{id}",
        lanes: [1],
        phase: phase,
        requested_at: order.at,
        hangar_id: if(phase != :waiting, do: 1),
        amount: amount(s, phase, order)
      }
    end
  end

  def customers(_), do: []

  # Freeze the approach allowance at clearance. At the coupling, only the
  # measured unfilled space in the two independent tanks remains promised.
  defp amount(s, :waiting, _) do
    flight = Mass.add(Vehicle.fuel_needed(s.vehicle), Mass.kg(300))
    Mass.add(FuelTank.space(s.cargo), Mass.lesser(flight, s.vehicle.tank.capacity))
  end

  defp amount(s, :fueling, _),
    do: Mass.add(FuelTank.space(s.cargo), Vehicle.fuel_needed(s.vehicle))

  defp amount(_, :departing, _), do: Mass.grams(0)
  defp amount(_, _, order), do: order.amount

  def advance(%{tankers: fleet} = w, _) when map_size(fleet) == 0, do: w

  def advance(w, now) do
    w = drain(w, now)

    w =
      Enum.reduce(Enum.sort(w.tankers), w, fn
        {id, %{mode: :returning, leg: 4, speed: 0, travel: 0} = s}, acc ->
          net = acc.tanker_clearance || %__MODULE__{air: air()}

          if Map.has_key?(net.orders, id) or Enum.any?(net.air.pending, &(&1.from == id)) do
            acc
          else
            %{acc | tanker_clearance: %{net | air: say(net.air, id, s.cycle, :request, now)}}
          end

        _, acc ->
          acc
      end)

    if net = w.tanker_clearance do
      orders = Map.reject(net.orders, fn {id, _} -> w.tankers[id].mode == :outbound end)

      cond do
        orders != net.orders ->
          # The log has the spoken text. Keep only active orders here so a
          # long wait never loses its receipt to the radio's history limit.
          history = Enum.filter(net.air.history, &Map.has_key?(orders, max(&1.from, &1.to)))
          net = %{net | orders: orders, air: %{net.air | history: history}}
          assign(%{w | tanker_clearance: net}, now)

        Enum.any?(orders, fn {_, o} -> is_nil(o.amount) end) ->
          assign(w, now)

        true ->
          w
      end
    else
      w
    end
  end

  defp assign(w, at) do
    assigned = Argosy.assign_hangars(%{w | at: at})
    %{assigned | at: max(w.at, at)}
  end

  # Called only after the desk checked this order against the full register.
  def grant(w, %{kind: :tanker, id: "tanker-" <> n, amount: amount}) do
    id = String.to_integer(n)
    %{amount: nil, cycle: cycle} = w.tanker_clearance.orders[id]
    w = put_in(w.tanker_clearance.orders[id].amount, amount)
    update_in(w.tanker_clearance.air, &say(&1, id, cycle, :clearance, w.at))
  end

  defp drain(%{tanker_clearance: nil} = w, _), do: w

  defp drain(w, now) do
    case Radio.take_due(w.tanker_clearance.air, now) do
      :idle ->
        w

      {at, calls, air} ->
        heard = Enum.reduce(calls, put_in(w.tanker_clearance.air, air), &receive_call/2)
        next = if Enum.any?(calls, &(&1.kind == :request)), do: assign(heard, at), else: heard
        drain(next, now)
    end
  end

  defp receive_call(tx, w) do
    :addressed = Radio.receive_at(receiver(tx.to), tx, tx.finish)
    sender = if tx.from == 0, do: "Argosy", else: FuelNet.name(tx.from)
    logged = Universe.transmit(%{w | at: tx.finish}, nil, sender, tx.words)
    w = %{logged | at: max(tx.finish, w.at)}
    id = max(tx.from, tx.to)
    %{cycle: cycle, mode: :returning, leg: 4} = w.tankers[id]
    true = tx.ref == cycle

    case tx.kind do
      :request ->
        put_in(w.tanker_clearance.orders[id], %{cycle: cycle, at: tx.finish, amount: nil})

      :clearance ->
        update_in(w.tanker_clearance.air, &say(&1, id, cycle, :readback, tx.finish))

      :readback ->
        put_in(w.tankers[id].mode, :approaching)
    end
  end

  defp air, do: Radio.survey(%Radio{}, %{0 => nil, 1 => nil, 2 => nil})
  defp receiver(id), do: Receiver.tune(id, [Radio.calls(), Radio.tower()])

  defp say(air, id, cycle, kind, at) do
    name = FuelNet.name(id)

    {from, to, channel, words} =
      case kind do
        :request ->
          {id, 0, Radio.calls(), "Argosy, #{name} holding for cargo and flight fuel at H01."}

        :clearance ->
          {0, id, Radio.tower(), "#{name}, cleared to approach H01. Confirm."}

        :readback ->
          {id, 0, Radio.calls(), "H01 confirmed, #{name} approaching."}
      end

    Radio.call(air, receiver(from), to, channel, cycle, kind, words, at)
  end

  def encode(nil), do: nil

  def encode(%{air: air, orders: orders}) do
    %{
      seq: air.seq,
      pending: Enum.map(air.pending, &pack/1),
      history: Enum.map(air.history, &pack/1),
      orders: for({id, o} <- orders, do: [id, o.cycle, o.at, o.amount && Mass.to_grams(o.amount)])
    }
  end

  defp pack(tx), do: [tx.seq, max(tx.from, tx.to), tx.ref, tx.kind, tx.start, tx.finish]

  def restore(nil), do: nil

  def restore(%{"seq" => seq, "pending" => pending, "history" => history, "orders" => rows})
      when is_integer(seq) and seq >= 0 and length(pending) <= 2 and length(history) <= 6 and
             length(rows) <= 2 do
    air = %{
      air()
      | seq: seq,
        pending: Enum.map(pending, &unpack/1),
        history: Enum.map(history, &unpack/1)
    }

    ids = Enum.map(air.pending ++ air.history, & &1.seq)
    true = Enum.uniq(ids) == ids and Enum.all?(ids, &(&1 <= seq))

    orders =
      Map.new(rows, fn [id, cycle, at, g]
                       when id in 1..2 and is_integer(at) and
                              (is_nil(g) or is_integer(g)) ->
        {id, %{cycle: cycle, at: at, amount: g && Mass.grams(g)}}
      end)

    true = map_size(orders) == length(rows)
    %__MODULE__{air: air, orders: orders}
  end

  defp unpack([seq, id, cycle, k, start, finish])
       when is_integer(seq) and seq > 0 and id in 1..2 and is_integer(cycle) and cycle > 0 do
    kind = Enum.find(@kinds, &(to_string(&1) == k))
    [%{finish: ^finish} = tx] = say(%{air() | seq: seq - 1}, id, cycle, kind, start).pending
    tx
  end

  @doc "Reject a saved approach without the matching order, readback and sole claim on H01."
  def validate!(w) do
    net = w.tanker_clearance || %__MODULE__{}
    pending = Map.new(net.air.pending, &{max(&1.from, &1.to), &1})
    true = map_size(pending) == length(net.air.pending)

    true = Enum.all?(Map.keys(net.orders) ++ Map.keys(pending), &Map.has_key?(w.tankers, &1))
    true = Enum.all?(net.air.history, &Map.has_key?(net.orders, max(&1.from, &1.to)))

    for {id, s} <- w.tankers do
      order = net.orders[id]
      tx = pending[id]

      calls =
        for c <- Enum.reverse(net.air.history),
            max(c.from, c.to) == id and c.ref == s.cycle,
            do: c

      if tx, do: true = tx.ref == s.cycle and s.mode == :returning and s.leg == 4
      if order, do: true = order.cycle == s.cycle and hd(calls).finish == order.at
      kinds = Enum.map(calls, & &1.kind)

      case s.mode do
        :returning when s.leg == 4 ->
          true = s.speed == 0 and s.travel == 0

          if order && order.amount,
            do: true = Mass.at_most?(amount(s, :fueling, order), order.amount)

          case {order, tx && tx.kind} do
            {nil, k} when k in [nil, :request] -> true = kinds == []
            {%{amount: nil}, nil} -> true = kinds == [:request]
            {%{amount: %Mass{}}, :clearance} -> true = kinds == [:request]
            {%{amount: %Mass{}}, :readback} -> true = kinds == [:request, :clearance]
          end

        mode when mode in [:approaching, :loading, :departing] ->
          true = match?(%{amount: %Mass{}}, order) and kinds == @kinds

        _ ->
          true = is_nil(order)
      end
    end

    if Enum.any?(net.orders, fn {_, o} -> o.amount != nil end) do
      rows = BerthRegister.customers(w)
      true = Enum.count(rows, &(&1.hangar_id == 1)) == 1
      true = Mass.at_most?(BerthRegister.promised(rows), w.argosy.tank.contents.remaining)
    end

    w
  end
end
