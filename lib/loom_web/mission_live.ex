defmodule LoomWeb.MissionLive do
  @moduledoc "The Quay can request a shared refill. Views and radio settings belong to each Director."
  use Phoenix.LiveView
  import LoomWeb.Instruments
  alias Loom.{BerthRegister, Forecast, Watch}

  @stills [
    {"landfall", "Jupiter approach"},
    {"quay", "Hangar deck"},
    {"reserve", "Tank district"},
    {"loom", "Fleet anchorage"}
  ]

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket), do: refresh_later()

    {:ok,
     socket
     |> assign(
       # The live model opens first. Without its file the deck shows stills alone.
       stills:
         if(LoomWeb.ArgosyModel.available?(), do: [{"live", "Live"} | @stills], else: @stills),
       frame: 0,
       skiff_model: LoomWeb.SkiffModel.available?(),
       finished: false,
       selected: nil,
       paused: nil,
       projection: nil,
       offset: 0,
       station: -1,
       band: "both",
       arrival_note: nil,
       drill: nil,
       watching: nil,
       hull: nil,
       trail: []
     )
     |> observe()}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    case socket.assigns.live_action do
      :ashgrove ->
        {:noreply,
         assign(socket,
           selected: nil,
           projection: nil,
           ring: Loom.RingWatch.read(),
           freight: params["view"] == "freight",
           bay:
             case Integer.parse(params["bay"] || "") do
               {n, ""} when n in 1..2024 -> n - 24
               _ -> nil
             end,
           review: params["view"] == "pickup"
         )}

      :radio ->
        {:noreply,
         assign(socket, selected: nil, projection: nil, drill: nil, station: -1, band: "both")}

      :quay ->
        {:noreply, assign(socket, selected: nil, projection: nil)}

      :watch ->
        {:noreply, socket |> assign(selected: nil, projection: nil, hull: nil) |> observe()}

      :fleet ->
        case find_ship(socket.assigns.world, params["id"]) do
          nil -> {:noreply, push_patch(socket, to: "/")}
          ship -> {:noreply, assign(socket, selected: ship.id, hull: ship.id, projection: nil)}
        end

      :map ->
        case find_ship(socket.assigns.world, params["id"]) do
          nil ->
            {:noreply, push_patch(socket, to: "/map/1")}

          ship ->
            {:noreply,
             socket
             |> assign(
               selected: ship.id,
               hull: ship.id,
               projection: nil,
               trail: Loom.Chart.track(ship.id)
             )
             |> observe()}
        end

      action when action in [:returns, :refinery, :works] ->
        {:noreply, assign(socket, selected: nil, projection: nil)}

      :forecast ->
        {:noreply, project(socket)}
    end
  end

  @impl true
  def handle_info(:refresh, %{assigns: %{live_action: :ashgrove}} = socket) do
    Process.send_after(self(), :refresh, 250)
    {:noreply, assign(socket, ring: Loom.RingWatch.read(), now: System.system_time(:second))}
  end

  def handle_info(:refresh, socket) do
    refresh_later()
    {:noreply, observe(socket)}
  end

  @impl true
  def handle_event("watch", %{"id" => id}, %{assigns: %{live_action: :watch}} = socket) do
    # Pressing the same one again lets the page lead with whatever comes next.
    watching = if socket.assigns.watching != id, do: id
    {:noreply, socket |> assign(watching: watching) |> observe()}
  end

  def handle_event("watch", _, socket), do: {:noreply, socket}

  def handle_event("pop_dredger", _, %{assigns: %{live_action: action}} = socket)
      when action in [:quay, :returns] do
    result = if Process.whereis(Loom.Flight), do: Loom.Flight.pop_dredger(), else: :offline

    note =
      case result do
        {:ok, visit} -> "#{visit} inbound · R in Unreal to cycle ships"
        :offline -> "Flight host offline."
        :busy -> "No safe approach. Try again."
      end

    {:noreply, socket |> assign(:arrival_note, note) |> observe()}
  end

  def handle_event("pop_dredger", _, socket), do: {:noreply, socket}

  def handle_event("refill", params, socket) do
    %{live_action: station, world: world} = socket.assigns
    next_batch = world.argosy.batch + 1

    if station == :quay and params["batch"] == to_string(next_batch) and
         world.argosy.gauge.fuel_kg < Loom.Tank.capacity_kg(world.argosy.tank) do
      # Concurrent viewers can request the same batch. The watch accepts it once.
      Watch.receive_batch(next_batch, :to_capacity)
    end

    {:noreply, observe(socket)}
  end

  def handle_event(
        "test_low",
        %{"id" => value},
        %{assigns: %{live_action: :fleet, hull: id, flight: active}} = socket
      )
      when is_integer(active) and active > 0 do
    if value == to_string(id), do: GenServer.call(Watch, {:test_low, id})
    {:noreply, observe(socket)}
  end

  def handle_event("test_low", _, socket), do: {:noreply, socket}

  def handle_event(
        "receiver",
        %{"station" => station, "band" => band},
        %{assigns: %{live_action: :radio}} = socket
      )
      when band in ["both", "calls", "tower"] do
    max_id = if socket.assigns.drill, do: 5, else: length(socket.assigns.world.skiffs)

    case Integer.parse(station) do
      {id, ""} when id >= -1 and id <= max_id ->
        {:noreply, assign(socket, station: id, band: band)}

      _ ->
        {:noreply, socket}
    end
  end

  def handle_event("drill", %{"mode" => mode}, %{assigns: %{live_action: :radio}} = socket) do
    now = System.system_time(:second)

    {:noreply,
     assign(socket, drill: if(mode == "start", do: now), now: now, station: -1, band: "both")}
  end

  def handle_event(event, _, socket) when event in ["drill", "receiver"], do: {:noreply, socket}

  def handle_event("frame", %{"index" => index}, socket) do
    frame =
      Enum.find(
        0..(length(socket.assigns.stills) - 1),
        socket.assigns.frame,
        &(to_string(&1) == index)
      )

    {:noreply, assign(socket, frame: frame)}
  end

  def handle_event("finish", _, socket),
    do: {:noreply, assign(socket, finished: !socket.assigns.finished)}

  def handle_event("follow", %{"id" => id}, socket) do
    ship = find_ship(socket.assigns.world, id)
    {:noreply, assign(socket, selected: ship && ship.id)}
  end

  def handle_event("pause", _, socket) do
    paused = if socket.assigns.paused, do: nil, else: socket.assigns.world.radio
    {:noreply, assign(socket, paused: paused)}
  end

  def handle_event("project", _, socket), do: {:noreply, socket |> observe() |> project()}

  def handle_event("scrub", %{"offset" => value}, socket) when is_binary(value) do
    case Integer.parse(value) do
      {offset, ""} when offset in 0..180 -> {:noreply, assign(socket, offset: offset)}
      _ -> {:noreply, socket}
    end
  end

  defp project(socket) do
    assign(socket,
      projection: Forecast.project(socket.assigns.world, socket.assigns.now),
      offset: 0
    )
  end

  defp find_ship(world, id), do: Enum.find(world.skiffs, &(to_string(&1.id) == id))
  defp refresh_later, do: Process.send_after(self(), :refresh, 1_000)

  defp observe(socket) do
    world = Watch.read()
    customers = BerthRegister.customers(world)
    queue = BerthRegister.queue(customers)
    sync = Loom.Flight.status()

    socket
    |> assign(
      world: world,
      ring: Loom.RingWatch.read(),
      flight: Loom.Flight.linked(sync),
      workers: if(sync, do: sync.owners, else: %{}),
      tug: Loom.Return.survey(sync),
      incoming: Loom.Inbound.list(sync),
      grants: if(sync, do: map_size(sync.entities), else: 0),
      survey:
        if(socket.assigns.live_action in [:map, :watch], do: Loom.Chart.snapshot(world, sync)),
      queue: queue,
      now: System.system_time(:second),
      lanes: Map.new(Enum.filter(customers, & &1.hangar_id), &{&1.hangar_id, &1}),
      promised: BerthRegister.promised_kg(customers),
      hold: hold_reason(world, queue)
    )
    |> look_out(customers)
  end

  defp look_out(%{assigns: %{live_action: :watch} = now} = socket, customers) do
    sight = %{
      world: now.world,
      ships: now.survey.ships,
      customers: customers,
      queue: now.queue,
      tug: now.tug,
      incoming: now.incoming,
      line: now.ring && now.ring.line,
      pace: Loom.Pace.read(),
      flight: now.flight,
      now: now.now
    }

    view = LoomWeb.Lookout.view(sight, now.watching)
    hull = LoomWeb.Lookout.hull(view)
    # The picture keeps its own trail. It needs the past only when it turns to another Skiff.
    trail =
      if hull == now.hull, do: now.trail, else: if(hull, do: Loom.Chart.track(hull), else: [])

    assign(socket, view: view, hull: hull, trail: trail)
  end

  defp look_out(socket, _), do: socket

  defp hold_reason(_, []), do: "No pending requests"

  defp hold_reason(world, [first | _]) do
    case BerthRegister.clearance(
           BerthRegister.customers(world),
           first,
           world.argosy.gauge.fuel_kg
         ) do
      {:ok, _} ->
        "Awaiting assignment"

      {:error, :occupied} when first.id == :dredger ->
        "H03 occupied · waiting for clearance"

      {:error, :occupied} when first.kind in [:maintenance, :tanker] ->
        "H0#{hd(first.lanes)} occupied · waiting for clearance"

      {:error, :occupied} ->
        "All lanes committed"

      {:error, :insufficient_fuel} ->
        "Awaiting refinery supply"
    end
  end
end
