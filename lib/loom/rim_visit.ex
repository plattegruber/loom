defmodule Loom.RimVisit do
  @moduledoc """
  Each carrier hands back eight meters at its home stop. One free-flight
  corridor connects the crew to a tanker or H02. Only the Watch dispenses fuel.
  """
  alias Loom.{Argosy, Mass, Vehicle, Propellant, Pump, QuayRadio, Radio, RimDrone, Universe}
  @enforce_keys [:pitch]
  defstruct [:pitch, :bed, :active, :pump_at, meter: 0, visits: 0, paid_s: 0]

  @type t :: %__MODULE__{
          pitch: integer(),
          bed: nil | 13..18 | {:magnet, pos_integer()},
          active: nil | 8111..8178,
          pump_at: nil | integer(),
          meter: non_neg_integer(),
          paid_s: non_neg_integer(),
          visits: non_neg_integer()
        }
  alias Loom.{TrussBeds, MobileService}
  defp ids({:magnet, _}), do: 8171..8178
  defp ids(nil), do: 8111..8118
  defp ids(bed), do: TrussBeds.ids(bed)
  def encode(nil), do: nil
  def encode(%{bed: {:magnet, n}} = s), do: %{Map.from_struct(s) | bed: %{magnet: n}}
  def encode(s), do: Map.from_struct(s)
  def restore(nil), do: nil

  def restore(%{"pitch" => p, "active" => id, "pump_at" => t, "meter" => g, "visits" => n} = row)
      when p in -23..2000 and ((id in 8111..8178 and rem(id, 10) in 1..8) or is_nil(id)) and
             (is_integer(t) or is_nil(t)) and
             is_integer(g) and g >= 0 and is_integer(n) and n >= 0,
      do: checked_restore(Map.get(row, "bed"), p, id, t, g, n, Map.get(row, "paid_s", 0))

  defp checked_restore(b, p, id, t, g, n, s) when s in 0..240 do
    b =
      case b do
        %{"magnet" => n} when is_integer(n) and n in 1..2024 -> {:magnet, n}
        value when is_nil(value) or value in 13..18 -> value
      end

    true = is_nil(id) or id in ids(b)
    %__MODULE__{bed: b, pitch: p, active: id, pump_at: t, meter: g, visits: n, paid_s: s}
  end

  # M records carry cumulative per-engine grams, except on the handover
  # from a pre-upgrade flight where only the old team total existed.
  def evidence(progress, i), do: evidence(progress, i, nil)

  def evidence(progress, i, bed) do
    prefix = if match?({:magnet, _}, bed), do: "N", else: "M"
    rows = String.split(progress, ";")

    with [m] <- Enum.filter(rows, &String.starts_with?(&1, "#{prefix},#{i},")),
         [_, _ | readings] <- String.split(m, ","),
         {:ok, burn} <- unpack(readings) do
      row = Enum.find(rows, "", &String.starts_with?(&1, "R,#{i},"))
      {burn, report(String.split(row, ","))}
    else
      _ -> nil
    end
  end

  defp unpack(["legacy"]), do: {:ok, :handover}

  defp unpack(x) when length(x) == 8 do
    values = Enum.map(x, &Integer.parse/1)

    if Enum.all?(values, fn
         {g, ""} when g in 0..1_000_000 -> true
         _ -> false
       end),
       do: {:ok, Enum.map(values, fn {g, _} -> Mass.grams(g) end)}
  end

  defp unpack(_), do: nil

  defp report(["R", _, id, leg, g, x, y, z, v, tip, door, _resume]) do
    case Enum.map([id, leg, g, x, y, z, v, tip, door], &Integer.parse/1) do
      [{id, ""}, {leg, ""}, {burn, ""}, {x, ""}, {y, ""}, {z, ""}, {v, ""}, {tip, ""}, {door, ""}]
      when id in 8111..8178 and rem(id, 10) in 1..8 and leg in 0..16 and burn in 0..500_000 and
             v >= 0 and tip >= 0 and
             door in 0..1000 ->
        %{
          id: id,
          leg: leg,
          burn: burn,
          pos: [x / 1000, y / 1000, z / 1000],
          speed: v,
          tip: tip,
          door: door
        }

      _ ->
        nil
    end
  end

  defp report(fields) when length(fields) == 15 do
    {raw, [provider, ref, ms]} = Enum.split(fields, 12)

    with %{id: _} = r <- report(raw),
         {k, ""} when k in 1..2 <- Integer.parse(provider),
         {ticket, ""} when ticket > 0 <- Integer.parse(ref),
         {elapsed, ""} when elapsed in 0..240_000 <- Integer.parse(ms) do
      Map.merge(r, %{provider: k, ref: ticket, ms: elapsed})
    else
      _ -> nil
    end
  end

  defp report(_), do: nil

  @doc """
  Account for unloaded teams together. Only one member may be on the
  service route. A different team with sufficient reserves can still
  finish its duty. Outstanding readings stay with the foreman until
  accepted, and a duplicate after a restart cannot debit a second time.
  """
  def arrivals(w, reports, t) do
    active = if w.relief && w.relief.active, do: {w.relief.pitch, w.relief.bed}
    sorted = Enum.sort_by(reports, fn {i, b, _} -> {{i, b} != active, i, b} end)

    {w, settled, order} =
      Enum.reduce(sorted, {w, [], nil}, fn {i, bed, {loads, _} = packet}, {acc, done, tag} ->
        key = if match?({:magnet, _}, bed), do: {:magnet, i}, else: i

        case step(acc, {i, bed}, packet, t) do
          {world, nil} ->
            {world, [key | done], tag}

          {world, :busy} ->
            # Commit every meter at home even when another pilot owns the
            # route. A waiting crew keeps its pitch in the foreman's book.
            first = world.rim_drones[Enum.at(ids(bed), 0)]

            candidate =
              if first && first.duty >= duty(i, bed), do: world, else: land(world, i, loads, bed)

            world = %{world | rim_drones: candidate.rim_drones}
            if waiting?(world, bed), do: {world, done, tag}, else: {world, [key | done], tag}

          {world, new_tag} ->
            {world, done, new_tag}
        end
      end)

    {w, {:accounted, settled, order}}
  end

  defp waiting?(w, bed),
    do:
      Enum.any?(ids(bed), fn id ->
        match?(%{state: :seeking}, w.rim_drones[id])
      end)

  # Magnet orders can serve already surveyed saddles out of pitch order.
  defp duty(_i, {:magnet, n}), do: n
  defp duty(i, _), do: i + 24

  def step(w, {i, bed}, {loads, report}, t)
      when bed in 13..18 or (is_tuple(bed) and elem(bed, 0) == :magnet) do
    first = w.rim_drones[Enum.at(ids(bed), 0)]

    cond do
      w.relief && w.relief.active && {w.relief.pitch, w.relief.bed} != {i, bed} ->
        {w, :busy}

      w.relief && w.relief.pitch == i && w.relief.bed == bed ->
        process_at_home(w, i, report, t)

      first && first.duty == duty(i, bed) && waiting?(w, bed) ->
        # Already charged while queued. Claim the route without another landing.
        visit = %__MODULE__{pitch: i, bed: bed, visits: (w.relief && w.relief.visits) || 0}
        process_at_home(%{w | relief: visit}, i, report, t)

      first && first.duty >= duty(i, bed) ->
        {w, nil}

      true ->
        process_at_home(land(w, i, loads, bed), i, report, t)
    end
  end

  def step(w, i, {loads, report}, t) when is_integer(i) do
    w = if is_nil(w.relief) or w.relief.pitch < i, do: land(w, i, loads, nil), else: w
    process_at_home(w, i, report, t)
  end

  defp process_at_home(w, i, report, t) do
    if w.relief.pitch == i do
      w = w |> process(report, t) |> choose(t)

      w =
        if MobileService.quoting?(w, w.relief.active),
          do: MobileService.decide(w, t, mount(w.relief, w.relief.active)),
          else: w

      v = w.relief
      d = w.rim_drones[v.active]

      tag =
        if d do
          # At start of each leg the pilot subtracts its local cumulative fuel meter.
          allowance = Mass.to_grams(Vehicle.fuel(d.vehicle)) + v.meter

          if MobileService.quoting?(w, v.active),
            do: "V,#{i},#{v.active},quoting,0",
            else: "V,#{i},#{v.active},#{d.state},#{allowance}"
        end

      {w, tag}
    else
      {w, nil}
    end
  end

  defp land(w, i, loads, bed) do
    team =
      case bed do
        nil -> 1
        {:magnet, _} -> 7
        _ -> TrussBeds.team(bed)
      end

    n = duty(i, bed)

    rows =
      for j <- 1..8, into: %{} do
        id = 8100 + 10 * team + j
        # A partial old haul has no individual readings. Commission at home.
        initial = if loads == :handover, do: 60 + 7 * (j - 1), else: 83 + 3 * (j - 1)
        d = w.rim_drones[id] || RimDrone.new(team, j, Mass.kg(initial))

        d =
          if loads == :handover do
            %{d | duty: n}
          else
            case RimDrone.attach(d, n) do
              {:ok, locked} -> RimDrone.observe(locked, n, :home, Enum.at(loads, j - 1))
              _ -> d
            end
          end

        # Only an empty, released shoe is eligible. No release in transit.
        d =
          case RimDrone.consider(d, allowance(bed)) do
            {:ok, decision} -> decision
            _ -> d
          end

        {id, d}
      end

    %{
      w
      | rim_drones: Map.merge(w.rim_drones, rows),
        relief: %__MODULE__{pitch: i, bed: bed, visits: (w.relief && w.relief.visits) || 0}
    }
  end

  # A dispatch allowance is a budget, never a replacement for the meters.
  defp allowance({:magnet, _}), do: RimDrone.allowance(:magnet)
  defp allowance(b), do: RimDrone.allowance(b)

  defp choose(%{relief: %{active: nil}} = w, t) do
    case Enum.find(ids(w.relief.bed), &(w.rim_drones[&1].state == :seeking)) do
      nil ->
        w

      id ->
        put_in(w.relief.active, id)
        |> MobileService.start(id, t)
    end
  end

  defp choose(w, _), do: w

  @spec home_seat(integer(), 8111..8118) :: [float()]
  def home_seat(pitch, id) when id in 8111..8118 do
    j = id - 8111
    angle = 2 * :math.pi() * Loom.RingProduction.physical(pitch) / 3000
    dx = if rem(j, 4) < 2, do: -9, else: 9
    dz = if rem(j, 2) == 0, do: -5.5, else: 5.5

    [
      -3030 + :math.cos(angle) * dx + :math.sin(angle) * dz,
      -126_342.95 + if(j < 4, do: -2.675, else: 2.675),
      -30173.978 - :math.sin(angle) * dx + :math.cos(angle) * dz
    ]
  end

  # Empty carriers return to the parked pickup datum, facing -X.
  # The tank probe is 120 mm behind the shoe's reference point.
  defp mount(%{bed: nil, pitch: p}, id), do: home_seat(p, id)

  # OT_pack faces +Y at the door. Its yoke sits 14 m beyond the
  # 4.811 m half-depth of the winding. The probe offset is 120 mm.
  defp mount(%{bed: {:magnet, _}}, id) do
    j = id - 8171

    [
      -3100 + if(rem(j, 4) < 2, do: -9, else: 9),
      -126_180.590 + 18.811 + if(j < 4, do: -2.675, else: 2.675),
      -30173.978 + if(rem(j, 2) == 0, do: -5.5, else: 5.5)
    ]
  end

  defp mount(%{bed: b}, id) do
    j = rem(id, 10) - 1
    {x, y, z} = TrussBeds.datum(b)

    [
      x - 30 - 26.36 + if(j < 4, do: -2.675, else: 2.675),
      -128_066.59 + y + 0.005 + if(rem(j, 4) < 2, do: 9, else: -9),
      -30259.978 + z + if(rem(j, 2) == 0, do: -5.5, else: 5.5)
    ]
  end

  defp process(w, %{id: id} = r, t) do
    if MobileService.accepts?(w, id, r), do: account(w, r, t), else: w
  end

  defp process(w, _, _), do: w

  defp account(%{relief: %{active: id, meter: prev}} = w, %{id: id, burn: burn} = r, t)
       when burn >= prev do
    d = w.rim_drones[id]
    vehicle = Vehicle.meter(d.vehicle, Mass.add(d.vehicle.burned, Mass.grams(burn - prev)))

    w = %{
      w
      | relief: %{w.relief | meter: burn},
        rim_drones: Map.put(w.rim_drones, id, %{d | vehicle: vehicle})
    }

    if MobileService.mobile?(w, id) and r.leg != 16 do
      MobileService.service(w, r)
    else
      direct_or_home(w, d, id, vehicle, r, t)
    end
  end

  defp account(w, _, _), do: w

  defp direct_or_home(w, d, id, vehicle, r, t) do
    case {d.state, r.leg} do
      {:seeking, 3} ->
        links = Radio.survey(w.air, %{0 => [0, 0, 0], id => r.pos}).links

        if id in links[0] do
          # Preserve the other quay listeners already surveyed by the watch.
          peers = Enum.uniq([id | Map.get(w.air.links, 0, [])])

          w
          |> put_in(
            [Access.key(:air), Access.key(:links)],
            Map.merge(w.air.links, %{0 => peers, id => [0]})
          )
          |> QuayRadio.hail_drones()
        else
          w
        end

      {:approaching, 8} when r.tip < 12 and r.door == 1000 and r.speed < 2 ->
        [x, y, z] = r.pos

        if abs(x - 5.73) < 0.012 and abs(y + 210.9695) < 0.012 and abs(z + 0.18) < 0.012 do
          w = put_in(w.rim_drones[id].state, :fueling)

          put_in(w.relief.pump_at, t)
          |> Universe.transmit(nil, "Argosy", "#{Radio.name(id)} connected at H02.")
        else
          w
        end

      {:departing, k} when k in 11..15 ->
        [x, _, z] = r.pos

        if x >= 99.98 and z >= 60.98,
          do: put_in(w.rim_drones[id].state, :returning) |> Argosy.assign_hangars(),
          else: w

      {:returning, 16} when r.speed < 2 ->
        [x, y, z] = r.pos

        # The same eight shoes as the truss carrier. A stopped pilot at
        # the 4 m stand-off is still outside the crew.
        [sx, sy, sz] = mount(w.relief, id)

        if abs(x - sx) < 0.03 and abs(y - sy) < 0.03 and abs(z - sz) < 0.03 do
          # The quote was an estimate. Recheck a partial fill against the
          # actual return burn before allowing the crew to take another duty.
          returned = %{d | vehicle: vehicle, state: :ready, requested_at: nil, next_cost: nil}

          ready =
            if MobileService.mobile?(w, id) do
              {:ok, reviewed} =
                RimDrone.consider(returned, d.next_cost || allowance(w.relief.bed))

              reviewed
            else
              returned
            end

          %{
            w
            | rim_drones: Map.put(w.rim_drones, id, ready),
              relief: %{w.relief | active: nil, meter: 0, paid_s: 0, visits: w.relief.visits + 1}
          }
          |> leave_quay(id)
          |> Universe.transmit(nil, Radio.name(id), "Back on the carrier at Old Town.")
        else
          w
        end

      _ ->
        w
    end
  end

  defp leave_quay(w, id) do
    update_in(w.air.links, fn links ->
      links |> Map.delete(id) |> Map.new(fn {peer, others} -> {peer, List.delete(others, id)} end)
    end)
  end

  def pump(%{relief: %{active: id, pump_at: at}} = w, t) when is_integer(at) and t > at do
    d = w.rim_drones[id]
    need = Vehicle.fuel_needed(d.vehicle)
    amount = Pump.amount(Propellant.pump(), t - at, need, w.argosy.tank.contents.remaining)
    done = amount == need

    d = %{
      d
      | vehicle: Vehicle.refuel(d.vehicle, amount),
        state: if(done, do: :departing, else: :fueling)
    }

    w = Argosy.dispense(w, amount, t)

    %{
      w
      | rim_drones: Map.put(w.rim_drones, id, d),
        relief: %{w.relief | pump_at: if(!done, do: t)}
    }
  end

  def pump(w, _), do: w
end
