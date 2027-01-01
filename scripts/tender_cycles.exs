# MIX_ENV=test mix run --no-start scripts/tender_cycles.exs
# Closed workload. Only a completed fill starts the next work interval for a held crew.
# No connection, stock writes, flight commands, or new entities.
defmodule TenderCycles do
  alias Loom.{Argosy, FuelTank, Mass, Propellant, Pump, RimDrone, Tender, TrussBeds, Vehicle}
  @h 3600
  @duration 28 * 24 * @h
  # One whole crew returning at reserve could ask for this much.
  @crew_refill 8 * (110_000 - Mass.to_grams(RimDrone.reserve()))

  # Fuel02 -> Fuel03, in grams. 8111 and 8171 were on H02 service.
  # Substitute shoe 3 on the same carrier for their contaminated readings.
  defp recorded do
    rows = Path.expand("../test/fixtures/old_town_meter_delta.csv", __DIR__)

    beds =
      rows
      |> File.stream!()
      |> Stream.drop(1)
      |> Enum.map(fn row ->
        [id, _, _, g] =
          row |> String.trim() |> String.split(",") |> Enum.map(&String.to_integer/1)

        {id, g}
      end)
      |> Enum.sort()
      |> Enum.map(&elem(&1, 1))
      |> Enum.chunk_every(8)

    [[21484, 21481, 21484, 21482, 28524, 28484, 28505, 28549] | beds] ++
      [
        [21553, 21551, 21553, 21551, 28571, 28572, 28599, 28600],
        [15166, 15166, 15166, 15166, 15167, 15167, 15167, 15167]
      ]
  end

  defp demand(mode, spread) do
    beds = Enum.map(TrussBeds.lanes(), &TrussBeds.bed/1) ++ [:magnet]

    for {{bed, readings}, i} <- Enum.with_index(Enum.zip(beds, recorded()), 1) do
      costs = List.duplicate(RimDrone.allowance(bed), 8)
      burns = if mode == :budget, do: costs, else: Enum.map(readings, &Mass.grams/1)
      crew = for j <- 1..8, do: RimDrone.new(i, j, Mass.kg(110))

      duration =
        case mode do
          :budget -> 14 * @h
          :near -> round(if(bed == :magnet, do: 13.27, else: 14.4) * @h)
        end

      start = if spread == :staggered, do: div(duration * (i - 1), 7), else: 0

      %{
        crew: crew,
        bed: bed,
        at: start,
        duration: duration,
        costs: costs,
        burns: burns,
        start: start
      }
    end
  end

  # Advance independent flights only as far as the next real fuel refusal.
  defp next_call(%{crew: [first | _] = crew} = job, pause) do
    duty = first.duty + 1

    case RimDrone.dispatch(crew, duty, job.costs) do
      {:locked, locked} ->
        home =
          Enum.zip_with(locked, job.burns, fn d, b ->
            back = RimDrone.observe(d, duty, :home, b)
            true = Mass.at_most?(RimDrone.reserve(), Vehicle.fuel(back.vehicle))
            back
          end)

        next_call(%{job | at: job.at + job.duration, crew: home}, pause)

      {:held, roster} ->
        by_id = Map.new(roster, &{&1.id, &1})

        %{stops: [stop]} =
          Tender.quote(by_id, nil, Argosy.tender_capacity(), Propellant.pump(), :full)

        true = stop.bed == job.bed

        %{
          job: %{job | crew: roster},
          due: job.at,
          order: stop,
          service: pause.bed + pause.shoe * length(stop.pilots) + stop.seconds
        }
    end
  end

  defp fill(call, at, pause) do
    fills = Map.new(call.order.pilots)

    crew =
      for d <- call.job.crew do
        amount = Map.get(fills, d.id, Mass.grams(0))
        %{d | state: :ready, next_cost: nil, vehicle: Vehicle.refuel(d.vehicle, amount)}
      end

    next_call(%{call.job | crew: crew, at: at}, pause)
  end

  # Surveyed DT-01 reference points. The line-haul trial starts/ends at 8171.
  defp marker(:entry), do: {-3109, -126_168.454, -30179.478}
  defp marker(:magnet), do: {-3100, -126_161.779, -30173.978}

  defp marker(bed) do
    {x, y, z} = TrussBeds.datum(bed)
    {x - 56.36, y - 128_066.585, z - 30259.978}
  end

  # Straight stopped-to-stopped proxy, symmetric 0.2 m/s^2 ramps.
  defp local(a, a, _), do: 0

  defp local(a, b, speed) do
    {x, y, z} = marker(a)
    {u, v, w} = marker(b)
    distance = :math.sqrt((x - u) ** 2 + (y - v) ** 2 + (z - w) ** 2)
    peak = min(speed, :math.sqrt(distance * 0.2))
    ceil(distance / peak + peak / 0.2)
  end

  def simulate(config) do
    limit = config.capacity
    jobs = demand(config.mode, config.spread)
    7 = length(jobs)
    calls = Enum.map(jobs, &next_call(&1, config))

    initial = %{
      tank: FuelTank.new(limit, limit),
      trips: 0,
      at: 0,
      moved: 0,
      loaded: 0,
      waits: [],
      site: :argosy,
      position: :entry,
      served: MapSet.new()
    }

    {state, remaining} = run(calls, initial, config)
    true = state.moved == state.loaded + Mass.to_grams(FuelTank.space(state.tank))
    active_time = Enum.sum(for j <- jobs, do: @duration - j.start)
    open = for call <- remaining, call.due < @duration, do: @duration - call.due
    waits = Enum.sort(state.waits)
    lost = Enum.sum(waits) + Enum.sum(open)
    true = lost <= active_time
    true = Enum.all?(waits, &(&1 > 0))

    [
      length(waits),
      state.trips,
      round(state.moved / 1000),
      Float.round(100 * (1 - lost / active_time), 2),
      Float.round(Enum.at(waits, ceil(length(waits) * 0.95) - 1) / @h, 2),
      Float.round(Enum.max(waits ++ open) / @h, 2),
      length(open)
    ]
  end

  # An oldest-first call can never be overtaken because it costs more.
  defp run(calls, s, c) do
    [call | rest] = Enum.sort_by(calls, &{&1.due, &1.job.bed})
    fits = Mass.at_most?(call.order.amount, s.tank.remaining)
    # No advance knowledge of the next claimant when the queue is empty.
    recall =
      c.base == :argosy or Mass.to_grams(s.tank.remaining) < @crew_refill or
        (c.base == :sweep and MapSet.size(s.served) == length(calls))

    cond do
      s.at >= @duration ->
        {s, calls}

      s.site == :argosy ->
        depart = if c.base == :argosy, do: max(s.at, call.due), else: s.at

        if depart >= @duration do
          {s, calls}
        else
          run(
            calls,
            %{
              s
              | site: :works,
                served: MapSet.new(),
                position: :entry,
                at: depart + c.outbound,
                trips: s.trips + 1
            },
            c
          )
        end

      (call.due <= s.at and not fits) or
          (call.due > s.at and recall) ->
        need = FuelTank.space(s.tank)

        loaded_at =
          s.at + local(s.position, :entry, c.speed) + c.inbound + c.quay +
            Pump.seconds(c.loader, need) + Pump.seconds(c.loader, c.flight_refill)

        if loaded_at >= @duration do
          {s, calls}
        else
          run(
            calls,
            %{
              s
              | site: :argosy,
                at: loaded_at,
                loaded: s.loaded + Mass.to_grams(need),
                tank: FuelTank.credit(s.tank, need)
            },
            c
          )
        end

      true ->
        true = fits
        finish = max(s.at, call.due) + local(s.position, call.job.bed, c.speed) + call.service

        if finish >= @duration do
          {s, calls}
        else
          next = fill(call, finish, c)

          run(
            [next | rest],
            %{
              s
              | at: finish,
                position: call.job.bed,
                served: MapSet.put(s.served, call.job.bed),
                moved: s.moved + Mass.to_grams(call.order.amount),
                waits: [finish - call.due | s.waits],
                tank: FuelTank.debit(s.tank, call.order.amount)
            },
            c
          )
        end
    end
  end
end

# Treat flight propellant as a separate conservative 1 t reload allowance.
# Queue sensitivity covers a clear lane, a busy lane, and a returning drone.
IO.puts(
  "burns,start,base,cargo_kg,flight_h,delays,fills,outbound_trips,kg,available_pct,p95_h,max_h,open"
)

for mode <- [:near, :budget],
    spread <- [:staggered, :together],
    base <- [:argosy, :works, :sweep],
    cap <- [Loom.Argosy.tender_capacity(), Loom.Mass.kg(3500)],
    hours <- [25.190, 17.440, 12.368, 10.764],
    {name, shoe, queue, speed, flow} <- [
      {:clear, 58, 0, 1.0, 2},
      {:busy, 58, 908, 1.0, 2},
      {:slow, 120, 5732, 0.5, 2},
      {:welder, 58, 627, 1.0, 40}
    ] do
  c = %{
    base: base,
    mode: mode,
    spread: spread,
    outbound: round(hours * 1800),
    inbound: round(hours * 1800),
    capacity: cap,
    speed: speed,
    bed: 180 + 9,
    shoe: shoe,
    quay: queue + 58 + 9,
    loader: Loom.Pump.new(Loom.Mass.kg(flow)),
    flight_refill: Loom.Mass.kg(1000)
  }

  IO.puts(
    Enum.join(
      [mode, spread, base, Loom.Mass.to_kg(cap), hours, name | TenderCycles.simulate(c)],
      ","
    )
  )
end
