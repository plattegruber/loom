defmodule Loom.Refinery do
  @moduledoc """
  Parallel FIFO lines in the Argosy watch. Ice arrives on a millisecond flight
  receipt. The plant runs on station seconds, including during a renderer outage.
  Production and tank credits share the same durable write as the gauge.
  """
  alias Loom.{Argosy, Propellant}

  @lines 24
  def lines, do: @lines

  def running(lots) do
    lots |> Enum.filter(&(&1["state"] == "refining")) |> Enum.sort_by(&finish_key/1)
  end

  defp finish_key(lot), do: {lot["finish_at"], lot["accepted_at"], lot["id"]}

  @feed_g 100_000_000
  @seconds 72 * 3600
  @efficiency_bp 7500

  def lots(w),
    do: w.argosy.raw_ice |> Map.values() |> Enum.sort_by(&{&1["accepted_at"], &1["id"]})

  # Book previously accepted 6A receipts in the same order as new ones.
  # A stored booking never takes a new timestamp or a revised yield.
  def book(w) do
    # Reserve existing bookings first, including the original single line.
    # A late receipt cannot take another lot's slot.
    {raw, fixed} = Enum.split_with(lots(w), &(&1["state"] == "raw"))
    slots = Map.new(1..@lines, &{&1, 0})

    {free, rows} =
      Enum.reduce(fixed, {slots, w.argosy.raw_ice}, fn lot, {slots, rows} ->
        line = Map.get(lot, "line", 1)

        {Map.update!(slots, line, &max(&1, lot["finish_at"])),
         Map.put(rows, lot["id"], Map.put(lot, "line", line))}
      end)

    {_, booked} =
      Enum.reduce(raw, {free, rows}, fn lot, {slots, acc} ->
        {line, free} = Enum.min_by(slots, fn {i, t} -> {t, i} end)
        start = max(free, ceil_div(lot["accepted_at"], 1000))
        input = Propellant.grams(lot["mass_kg"])
        duration = ceil_div(input * @seconds, @feed_g)
        recoverable = round(input * lot["recoverable"])
        output = div(recoverable * @efficiency_bp, 10000)

        scheduled =
          Map.merge(lot, %{
            "state" => "queued",
            "line" => line,
            "start_at" => start,
            "finish_at" => start + duration,
            "efficiency_bp" => @efficiency_bp,
            "input_g" => input,
            "recoverable_g" => recoverable,
            "yield_g" => output,
            "residue_g" => input - output,
            "credited_g" => 0,
            "pending_g" => 0,
            "portions" => 0
          })

        {Map.put(slots, line, scheduled["finish_at"]), Map.put(acc, lot["id"], scheduled)}
      end)

    put_in(w.argosy.raw_ice, booked)
  end

  defp ceil_div(n, d), do: div(n + d - 1, d)

  def deadline(w) do
    w.argosy.raw_ice
    |> Map.values()
    |> Enum.map(fn lot ->
      case lot["state"] do
        "queued" -> lot["start_at"]
        "refining" -> lot["finish_at"]
        _ -> nil
      end
    end)
    |> Enum.reject(&is_nil/1)
    |> Enum.min(fn -> nil end)
  end

  def advance(w, now) do
    Enum.reduce(Enum.sort_by(lots(w), &finish_key/1), w, fn lot, world ->
      case lot do
        %{"state" => "queued", "start_at" => start} when start <= now ->
          running = %{lot | "state" => "refining"}

          world
          |> put(running, lot["start_at"])
          |> Loom.Universe.transmit(
            nil,
            "Refinery",
            "#{lot["id"]} on line #{lot["line"]}. Processing started."
          )
          |> process(running, now)

        %{"state" => "refining"} ->
          process(world, lot, now)

        %{"state" => "pending"} ->
          transfer(world, lot, now)

        _ ->
          world
      end
    end)
  end

  defp process(w, %{"finish_at" => finish} = lot, now) when finish <= now do
    done = %{lot | "state" => "pending", "pending_g" => lot["yield_g"]}

    w
    |> put(done, finish)
    |> Loom.Universe.transmit(
      nil,
      "Refinery",
      "#{lot["id"]} finished. #{Propellant.kg(lot["yield_g"])} kg recovered."
    )
    |> transfer(done, now)
  end

  defp process(w, _, _), do: w

  # The monotone gram offset names one disjoint portion of this lot.
  # Commit the cursor and the tank together. A replay can only see the
  # previous snapshot or the next one, even across a partial transfer.
  defp transfer(w, lot, now) do
    room =
      Propellant.grams(Loom.Tank.capacity_kg(w.argosy.tank)) -
        Propellant.grams(Loom.Tank.stock_kg(w.argosy.tank))

    amount = min(lot["pending_g"], room)
    left = lot["pending_g"] - amount

    cond do
      lot["pending_g"] == 0 ->
        put(w, Map.put(lot, "state", "settled"), now)

      amount <= 0 ->
        w

      true ->
        credited = lot["credited_g"] + amount

        receipt = %{
          "id" => "#{lot["id"]}/#{credited}",
          "batch" => w.argosy.batch + 1,
          "grams" => amount,
          "at" => now
        }

        updated =
          Map.merge(lot, %{
            "state" => if(left == 0, do: "settled", else: "pending"),
            "credited_g" => credited,
            "pending_g" => left,
            "portions" => lot["portions"] + 1,
            "last_portion" => receipt
          })

        w = w |> Argosy.credit(w.argosy.batch + 1, amount, now) |> put(updated, now)

        if left == 0 or lot["portions"] == 0 do
          message =
            if left == 0,
              do: "All output delivered.",
              else: "#{Propellant.kg(left)} kg waiting for tank space."

          Loom.Universe.transmit(
            w,
            nil,
            "Refinery",
            "#{lot["id"]} to #{w.argosy.tank.id} · #{Propellant.kg(amount)} kg. " <> message
          )
        else
          w
        end
    end
  end

  defp put(w, lot, at), do: put_in(%{w | at: max(w.at, at)}.argosy.raw_ice[lot["id"]], lot)
end
