# Distant expeditions. Isolated planning experiment, no live watch or game connection.
# Usage: elixir docs/plans/approach.exs
defmodule Approach do
  @day 86_400
  def start(seed, total, years, hours) do
    %{
      total: total,
      away: total,
      mean_trip_s: years * 365.25 * @day,
      dwell_s: round(hours * 3600),
      clock: :rand.seed_s(:exsss, seed),
      loads: :rand.seed_s(:exsss, seed + 1),
      index: 1,
      actors: %{},
      time: 0,
      area: 0,
      histogram: %{},
      max: 0,
      first: [],
      due: nil,
      min_bp: 2001,
      max_bp: 0,
      sum_bp: 0
    }
    |> schedule()
  end

  # Keep both generators in the checkpoint. A catch draw cannot change the traffic clock.
  defp schedule(%{away: 0} = f), do: %{f | due: nil}

  defp schedule(f) do
    {u, clock} = :rand.uniform_s(f.clock)
    dt = max(1, round(-:math.log(u) * f.mean_trip_s / f.away))
    %{f | due: f.time + dt, clock: clock}
  end

  # This models the cost of an individual *record* while local. No PID per
  # far hull. Dwell substitutes for arrival, service and outbound clearance.
  defp activate(f) do
    {basis, loads} = :rand.uniform_s(1001, f.loads)
    bp = 999 + basis
    {choice, loads} = :rand.uniform_s(3, loads)
    variant = elem({:split_keel, :old_crust, :blue_shelf}, choice - 1)

    a = %{
      visit: f.index,
      inbound_s: f.time,
      fuel_basis_points: bp,
      catch: variant,
      leaves_s: f.time + f.dwell_s
    }

    local = Map.put(f.actors, a.visit, a)
    first = if f.index <= 4, do: [a | f.first], else: f.first

    %{
      f
      | loads: loads,
        away: f.away - 1,
        actors: local,
        first: first,
        max: max(f.max, map_size(local)),
        index: f.index + 1,
        min_bp: min(f.min_bp, bp),
        max_bp: max(f.max_bp, bp),
        sum_bp: f.sum_bp + bp
    }
    |> schedule()
  end

  defp advance(f, t) do
    n = map_size(f.actors)
    true = f.away + n == f.total

    %{
      f
      | time: t,
        area: f.area + n * (t - f.time),
        histogram: Map.update(f.histogram, n, t - f.time, &(&1 + t - f.time))
    }
  end

  def until_time(f, t) when t >= f.time do
    {exit_at, id} =
      Enum.reduce(f.actors, {t + 1, nil}, fn {id, v}, pair -> min(pair, {v.leaves_s, id}) end)

    due = f.due || t + 1

    cond do
      exit_at > t and due > t ->
        advance(f, t)

      exit_at <= due ->
        f = advance(f, exit_at)
        # Exponential arrivals are memoryless. Refresh the rate for the new
        # population and use a distinct draw after each departure.
        g = %{f | away: f.away + 1, actors: Map.delete(f.actors, id)}
        until_time(schedule(g), t)

      true ->
        f |> advance(due) |> activate() |> until_time(t)
    end
  end

  def check(dwell) do
    start = start(7307, 20_000, 5, dwell)
    horizon = 365 * @day
    mid = until_time(start, 171 * @day + 647)
    durable = :erlang.term_to_binary(mid)
    saved = :erlang.binary_to_term(durable, [:safe])
    final = until_time(saved, horizon)
    true = final == until_time(start, horizon)
    true = final.min_bp >= 1000 and final.max_bp <= 2000
    n = final.index - 1
    busy = Enum.sum(for {k, v} <- final.histogram, k > 4, do: v)

    IO.puts(
      Enum.join(
        [
          dwell,
          n,
          Float.round(n / 365, 3),
          Float.round(final.area / horizon, 3),
          final.max,
          Float.round(100 * busy / horizon, 2),
          final.min_bp / 100,
          final.max_bp / 100,
          Float.round(final.sum_bp / n / 100, 2),
          byte_size(durable),
          map_size(mid.actors),
          "yes"
        ],
        ","
      )
    )
  end
end

if System.argv() == ["--sweep"] do
  IO.puts(
    "seed,arrivals,per_day,mean_local,peak_local,pct_time_above_four,mean_fuel_pct,identical_after_reload"
  )

  horizon = 365 * 86400

  for seed <- 7307..7338 do
    start = Approach.start(seed, 20_000, 5, 9)
    mid = Approach.until_time(start, 171 * 86400 + 647)
    durable = :erlang.term_to_binary(mid)
    final = Approach.until_time(:erlang.binary_to_term(durable, [:safe]), horizon)
    true = final == Approach.until_time(start, horizon)
    true = final.min_bp >= 1000 and final.max_bp <= 2000
    n = final.index - 1
    busy = Enum.sum(for {k, v} <- final.histogram, k > 4, do: v)

    IO.puts(
      Enum.join(
        [
          seed,
          n,
          Float.round(n / 365, 3),
          Float.round(final.area / horizon, 3),
          final.max,
          Float.round(100 * busy / horizon, 2),
          Float.round(final.sum_bp / n / 100, 2),
          "yes"
        ],
        ","
      )
    )
  end
else
  IO.puts(
    "local_hours,arrivals,per_day,mean_local,peak_local,pct_time_above_four,min_fuel_pct,max_fuel_pct,mean_fuel_pct,sample_snapshot_bytes,local_at_snapshot,identical_after_reload"
  )

  for dwell <- [0.5, 2, 8, 9, 12], do: Approach.check(dwell)
end
