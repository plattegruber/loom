defmodule Loom.Refinery do
  @moduledoc """
  Single FIFO line in the Argosy watch. Ice arrives on a millisecond flight
  receipt. The line runs on station seconds, including during a renderer outage.
  Production and tank credits share the same durable write as the gauge.
  """
  alias Loom.{Argosy, Propellant}

  @feed_g 100_000_000
  @seconds 72 * 3600
  @efficiency_bp 7500

  def lots(w), do: w.raw_ice |> Map.values() |> Enum.sort_by(&{&1["accepted_at"], &1["id"]})

  # Book previously accepted 6A receipts in the same order as new ones.
  # A stored booking never takes a new timestamp or a revised yield.
  def book(w) do
    {_, booked} =
      Enum.reduce(lots(w), {0, w.raw_ice}, fn lot, {free, acc} ->
        if lot["state"] == "raw" do
          start = max(free, ceil_div(lot["accepted_at"], 1000))
          input = Propellant.grams(lot["mass_kg"])
          duration = ceil_div(input * @seconds, @feed_g)
          recoverable = round(input * lot["recoverable"])
          output = div(recoverable * @efficiency_bp, 10000)

          scheduled =
            Map.merge(lot, %{
              "state" => "queued",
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

          {scheduled["finish_at"], Map.put(acc, lot["id"], scheduled)}
        else
          {max(free, lot["finish_at"]), acc}
        end
      end)

    %{w | raw_ice: booked}
  end

  defp ceil_div(n, d), do: div(n + d - 1, d)

  def deadline(w) do
    w.raw_ice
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
    Enum.reduce(lots(w), w, fn lot, world ->
      case lot do
        %{"state" => "queued", "start_at" => start} when start <= now ->
          running = %{lot | "state" => "refining"}

          world
          |> put(running, lot["start_at"])
          |> Argosy.transmit(nil, "Refinery", lot["id"] <> " on the line. Processing started.")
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
    |> Argosy.transmit(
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
    room = Propellant.grams(w.tank.capacity_kg) - Propellant.grams(w.tank.fuel_kg)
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
          "batch" => w.batch + 1,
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

        w = w |> Argosy.credit(w.batch + 1, amount, now) |> put(updated, now)

        if left == 0 or lot["portions"] == 0 do
          message =
            if left == 0,
              do: "All output delivered.",
              else: "#{Propellant.kg(left)} kg waiting for tank space."

          Argosy.transmit(
            w,
            nil,
            "Refinery",
            "#{lot["id"]} to #{w.tank.id} · #{Propellant.kg(amount)} kg. " <> message
          )
        else
          w
        end
    end
  end

  defp put(w, lot, at), do: %{w | raw_ice: Map.put(w.raw_ice, lot["id"], lot), at: max(w.at, at)}
end
