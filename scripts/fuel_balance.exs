# mix run --no-start scripts/fuel_balance.exs
# No watch, network or writes. A conservative supply sensitivity, not a flight replay.
defmodule Balance do
  alias Loom.{Argosy, Beam, Refinery, Return, Service, Tank}
  @day 86400
  @days 30
  @end_s @days * @day

  defp visits(seed, stay, t, i, raw) when t <= @end_s do
    seq = i |> Integer.to_string() |> String.pad_leading(4, "0")
    visit = "D07-" <> seq
    bp = 1000 + :erlang.phash2({:fuel, seed, i}, 1001)

    e =
      if i == 1,
        do: Return.initial(0, bp, "SplitKeel"),
        else: Return.admission(visit, bp, t * 1000)

    ice = Return.survey(%{entities: %{e["entity_id"] => e}, owners: %{}}).ice

    lot = %{
      "id" => ice.id,
      "state" => "raw",
      "mass_kg" => ice.mass_kg,
      "recoverable" => ice.recoverable,
      "accepted_at" => t * 1000
    }

    visits(seed, stay, t + stay + Beam.return_gap(seed, visit), i + 1, Map.put(raw, ice.id, lot))
  end

  defp visits(_, _, _, _, raw), do: raw

  defp run(seed, stay, burn) do
    w = Loom.Universe.new(0) |> Tank.commission()
    raw = visits(seed, round(stay * 3600), round(stay * 1800), 1, %{})
    lots = Refinery.book(put_in(w.argosy.raw_ice,raw)) |> Refinery.lots()
    # Charge each tug its entire order at acceptance. Ignore pending storage
    # above the bank limit. Start with the legacy tank completely empty.
    draws = Enum.map(lots, &{div(&1["accepted_at"], 1000), -Service.order_g() / 1.0e6})
    credits = for l <- lots, l["finish_at"] <= @end_s, do: {l["finish_at"], l["yield_g"] / 1.0e6}
    opening = (Loom.Tank.stock_kg(w.argosy.tank) - 48_000) / 1000
    events = Enum.sort(draws ++ credits ++ [{@day, 0}, {@end_s, 0}])

    {_, _, low, first} =
      Enum.reduce(events, {0, opening, opening, opening}, fn {t, d}, {last, stock, low, first} ->
        before = stock - burn * (t - last) / @day
        after_event = min(Loom.Tank.capacity_kg(w.argosy.tank) / 1000, before + d)
        floor = min(before, after_event)
        {t, after_event, min(low, floor), if(t <= @day, do: min(first, floor), else: first)}
      end)

    {length(draws) / @days, Enum.sum(Enum.map(credits, &elem(&1, 1))) / @days, first, low}
  end

  def show(stay, burn) do
    rows = for i <- 1..250, do: run(i, stay, burn)
    avg = fn j -> Float.round(Enum.sum(Enum.map(rows, &elem(&1, j))) / length(rows), 2) end
    minval = fn j -> Float.round(Enum.min(Enum.map(rows, &elem(&1, j))), 2) end

    IO.inspect(%{
      hours_on_station: stay,
      skiff_t_day: burn,
      visits_day: avg.(0),
      output_t_day: avg.(1),
      day_1_low_t: minval.(2),
      month_low_t: minval.(3),
      shortfalls: Enum.count(rows, &(elem(&1, 3) < 0))
    })
  end
end

for hours <- [1.5, 2, 3, 9, 18], do: Balance.show(hours, 40)
Balance.show(2, 50)
Balance.show(2, 30)
