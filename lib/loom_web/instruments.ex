defmodule LoomWeb.Instruments do
  @moduledoc "Presentation helpers for the Director's cockpit."
  use Phoenix.Component
  defp fuel_kg(vehicle), do: Loom.Mass.to_kg(Loom.Vehicle.fuel(vehicle))
  alias Loom.Radio
  alias LoomWeb.{ArgosyModel, SkiffModel}
  defp tuned("calls"), do: [Radio.calls()]
  defp tuned("tower"), do: [Radio.tower()]
  defp tuned("both"), do: [Radio.calls(), Radio.tower()]

  defp copies(tx, station, band, now) do
    cond do
      tx.start > now or Radio.frequency(tx) not in tuned(band) -> :silent
      station == -1 -> :monitor
      station == Radio.sender(tx) -> :own
      true -> Radio.receive_at(Radio.Receiver.tune(station, tuned(band)), tx, now)
    end
  end

  defp air_label(:monitor), do: "RX"
  defp air_label(:own), do: "Sent"
  defp air_label(:speaking), do: "Receiving"
  defp air_label(:overheard), do: "Overheard"
  defp air_label(:addressed), do: "To you"

  defp reception(w, station, band, now) do
    (w.air.pending ++ w.air.history)
    |> Enum.sort_by(&{&1.start, &1.seq}, :desc)
    |> Enum.flat_map(fn tx ->
      case copies(tx, station, band, now) do
        :silent -> []
        status -> [{tx, status}]
      end
    end)
  end

  defp service_state(w, s, now) do
    case Enum.find(w.air.pending, &(&1.ship == s.id)) do
      %{kind: :request} -> "Calling"
      %{start: at} when at > now -> "Reply in #{at - now}s"
      %{kind: :clearance} -> "Clearance"
      %{kind: :stand_by} -> "Stand by"
      %{kind: :readback} -> "Readback"
      nil -> phase(s.activity.phase)
    end
  end

  embed_templates "instruments/*"

  @doc "Format a Unix second for the UTC clock."
  @spec utc(integer()) :: String.t()
  def utc(at), do: at |> DateTime.from_unix!() |> Calendar.strftime("%H:%M:%S")

  def plant_status(w) do
    lots = Loom.Refinery.lots(w)

    case List.first(Loom.Refinery.running(lots)) do
      nil ->
        if Enum.any?(lots, &(&1["state"] == "pending")),
          do: "Awaiting tank space",
          else: "Line idle"

      lot ->
        lot["id"] <> " · finishes " <> plant_date(lot["finish_at"])
    end
  end

  defp plant_date(at), do: at |> DateTime.from_unix!() |> Calendar.strftime("%d %b %H:%M UTC")

  defp plant_mass(g) do
    whole = number(div(g, 1000))
    part = rem(g, 1000)

    if part == 0,
      do: whole,
      else: whole <> "." <> String.pad_leading(Integer.to_string(part), 3, "0")
  end

  defp duration_left(seconds) do
    minutes = div(max(seconds, 0) + 59, 60)
    hours = div(minutes, 60)
    days = div(hours, 24)

    cond do
      days > 0 -> "#{days}d #{rem(hours, 24)}h #{rem(minutes, 60)}m"
      hours > 0 -> "#{hours}h #{rem(minutes, 60)}m"
      true -> "#{minutes}m"
    end
  end

  defp plant_progress(l, now),
    do: max(0, min(100, 100 * (now - l["start_at"]) / (l["finish_at"] - l["start_at"])))

  defp catch_name(l), do: l["name"] || String.replace(l["variant"], ~r/([a-z])([A-Z])/, "\\1 \\2")
  defp destination(:dredger), do: "/returns"
  defp destination("tanker-" <> _), do: "/ashgrove#yard-fuel"
  defp destination(k) when is_binary(k), do: "/works"
  defp destination(n), do: "/fleet/#{n}"
  defp customer(:dredger), do: "Dredger 07"
  defp customer("tanker-" <> _ = id), do: Loom.TankerClearance.name(id)
  defp customer(k) when is_binary(k), do: Loom.Maintenance.name(k)
  defp customer(n), do: "Skiff #{pad(n)}"
  defp pad(id), do: String.pad_leading(to_string(id), 2, "0")

  defp number(kg) when is_float(kg) do
    [whole | part] = String.split(Loom.Propellant.label(kg), ".")
    Enum.join([number(String.to_integer(whole)) | part], ".")
  end

  defp number(kg), do: Regex.replace(~r/\B(?=(\d{3})+(?!\d))/, to_string(kg), ",")
  defp phase(:on_route), do: "On route"
  defp phase(:reserved), do: "Reserved"
  defp phase(:waiting), do: "Holding"
  defp phase(:approaching), do: "Approach"
  defp phase(:fueling), do: "Fueling"
  defp phase(:departing), do: "Departing"
  defp next_event(:on_route), do: "Radio call"
  defp next_event(:approaching), do: "Docking"
  defp next_event(:fueling), do: "Transfer"
  defp next_event(:departing), do: "Lane clear"
  # Without a flight link the watch knows a ship's phase, but not its next stop.
  defp duty(%{activity: %{phase: :on_route}} = ship, flight) when is_integer(flight),
    do: Loom.Post.task(ship)

  defp duty(ship, _), do: phase(ship.activity.phase)

  defp place(ship, flight) do
    case Loom.Skiff.berth(ship) do
      nil -> if flight, do: Loom.Post.stop(ship), else: "—"
      berth -> "H#{pad(berth)}"
    end
  end

  defp hail(:calling), do: "Calling Argosy"
  defp hail({:held, _}), do: "Awaiting readback"
  defp transmissions(messages, nil), do: messages
  defp transmissions(messages, id), do: Enum.filter(messages, &(&1.skiff_id == id))
  defp voice(%{from: "Watch"}), do: "Argosy watch"
  defp voice(%{from: "Skiff " <> _, skiff_id: id}), do: "Skiff #{pad(id)}"
  defp voice(%{from: name}), do: name
  defp signal([]), do: ""
  defp signal([msg | _]), do: "#{msg.at}-#{msg.skiff_id}-#{msg.from}"
  defp message_id(msg), do: "tx-#{msg.at}-#{msg.skiff_id}-#{:erlang.phash2(msg.text)}"

  defp chart_path(samples, field, floor, ceiling) do
    samples
    |> Enum.with_index()
    |> Enum.map_join(" ", fn {sample, offset} ->
      y = round(100 * (ceiling - Map.fetch!(sample, field)) / (ceiling - floor))
      if offset == 0, do: "M0 #{y}", else: "H#{offset} V#{y}"
    end)
  end

  @paths %{
    "map" => "M3 7l9-5 9 5-9 5zM3 12l9 5 9-5M3 17l9 5 9-5",
    "watch" => "M2 12q10-13 20 0q-10 13-20 0z M12 9a3 3 0 1 0 .01 0",
    "plus" => "M12 4v16M4 12h16",
    "check" => "M4 12l5 5L20 6",
    "quay" => "M3 4h7v7H3z M14 4h7v7h-7z M3 15h7v5H3z M14 15h7v5h-7z",
    "ship" => "M12 3 3 21l9-5 9 5z M12 3v13",
    "plot" => "M3 19h18 M3 14l6-6 4 4 7-8 M15 4h5v5",
    "ring" => "M12 2a10 10 0 1 0 10 10M12 6a6 6 0 1 0 6 6M12 2v4M18 12h4M2 12h4M12 18v4",
    "expand" => "M3 9V4h6m6 0h6v5m0 6v5h-6m-6 0H3v-5",
    "model" => "M12 2 21 7v10l-9 5-9-5V7z M3 7l9 5 9-5 M12 12v10",
    "close" => "M5 5l14 14M5 19 19 5",
    "antenna" =>
      "M9 15 12 8l3 7m-8 5h10m-5-5v5M6 4a8 8 0 0 0 0 11M18 4a8 8 0 0 1 0 11M8.5 7a4 4 0 0 0 0 5M15.5 7a4 4 0 0 1 0 5",
    "pause" => "M8 5v14M16 5v14",
    "play" => "M6 4v16l13-8z",
    "quiet" => "M3 9h4l5-4v14l-5-4H3z M16 10l5 5m-5 0 5-5",
    "audio" => "M3 9h4l5-4v14l-5-4H3z M16 9q3 3 0 6m3-9q6 6 0 12",
    "fuel" => "M12 2C10 6 5 10 5 14a7 7 0 1 0 14 0C19 10 14 6 12 2z M9 15q0 2 2 2",
    "arrow" => "M5 19 19 5 M7 5h12v12",
    "reset" => "M4 11a8 8 0 1 1 2 7M4 4v7h7",
    "clock" => "M12 3a9 9 0 1 0 .01 0M12 7v5l4 2"
  }

  @doc "Render a decorative line symbol beside its accessible label."
  @spec icon(map()) :: Phoenix.LiveView.Rendered.t()
  def icon(assigns) do
    assigns = assign(assigns, :path, Map.fetch!(@paths, assigns.name))

    ~H"""
    <svg
      class="icon"
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      stroke-width="1.65"
      stroke-linecap="round"
      stroke-linejoin="round"
      aria-hidden="true"
    ><path d={@path} /></svg>
    """
  end
end
