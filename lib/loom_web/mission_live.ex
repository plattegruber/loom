defmodule LoomWeb.MissionLive do
  @moduledoc "Read-only quay board. Selecting a hull follows it across lanes and mail runs."
  use Phoenix.LiveView
  alias Loom.{BerthRegister, Watch, Skiff}

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket), do: refresh_later()
    {:ok, socket |> assign(selected: nil) |> observe()}
  end

  @impl true
  def handle_info(:refresh, socket) do
    refresh_later()
    {:noreply, observe(socket)}
  end

  @impl true
  def handle_event("follow", %{"id" => id}, socket) do
    chosen = Enum.find(socket.assigns.world.skiffs, &(to_string(&1.id) == id))
    {:noreply, assign(socket, selected: chosen && chosen.id)}
  end

  defp observe(socket) do
    world = Watch.read()
    queue = BerthRegister.queue(world.skiffs)

    assign(socket,
      world: world,
      queue: queue,
      now: System.system_time(:second),
      lanes: Map.new(Enum.filter(world.skiffs, & &1.hangar_id), &{&1.hangar_id, &1}),
      promised: BerthRegister.promised_kg(world.skiffs),
      hold: hold_reason(world, queue)
    )
  end

  defp refresh_later, do: Process.send_after(self(), :refresh, 1_000)
  defp hold_reason(_, []), do: "No pending requests"

  defp hold_reason(world, [first | _]) do
    case BerthRegister.clearance(world.skiffs, first, world.gauge.fuel_kg) do
      {:error, :occupied} -> "All lanes committed"
      {:error, :insufficient_fuel} -> "Awaiting refinery supply"
    end
  end

  defp utc(at), do: at |> DateTime.from_unix!() |> Calendar.strftime("%H:%M:%S")
  defp pad(id), do: String.pad_leading(to_string(id), 2, "0")
  defp number(kg), do: Regex.replace(~r/\B(?=(\d{3})+(?!\d))/, to_string(kg), ",")
  defp phase(:on_route), do: "On route"
  defp phase(:waiting), do: "Holding"
  defp phase(:approaching), do: "Approach"
  defp phase(:fueling), do: "Fueling"
  defp phase(:departing), do: "Departing"

  defp transmissions(world, nil), do: world.radio
  defp transmissions(world, id), do: Enum.filter(world.radio, &(&1.skiff_id == id))
end
