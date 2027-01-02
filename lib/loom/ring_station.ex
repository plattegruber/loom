defmodule Loom.RingStation do
  @moduledoc """
  Standalone supervisors are available for offline fit tests. The live foreman joins Loom.Sync.
  """
  use Supervisor
  alias Loom.{RingHost, RingWatch}

  @spec children(binary() | nil) :: [Supervisor.child_spec() | {module(), keyword()}]
  def children(nil), do: []

  def children(_key) do
    [
      {RingWatch,
       path: Application.fetch_env!(:loom, :snapshot) <> ".ring.foreman", sync: Loom.Sync}
    ]
  end

  def start_link(opts), do: Supervisor.start_link(__MODULE__, opts)

  @impl true
  def init(opts) do
    path = Keyword.fetch!(opts, :path)
    RingWatch.prepare()

    sync =
      RingHost.options({path <> ".flight", true}, Keyword.fetch!(opts, :key))
      |> Keyword.put(:store, {path <> ".flight", :workfront})
      |> Keyword.update!(:types, fn types ->
        types
        |> Map.put("workfront", %{types["chord"] | events: %{}})
        |> Map.put("dipole", %{types["chord"] | events: %{}})
      end)
      |> Keyword.put(:transport, :tls_tunnel)
      |> Keyword.put(:port, Keyword.get(opts, :port, 14474))

    Supervisor.init([{ActorSync, sync}, {RingWatch, path: path <> ".foreman"}],
      strategy: :rest_for_one
    )
  end
end

defmodule Loom.RingWatch do
  @moduledoc """
  Sole foreman writer. The watch saves the assignment and the contact evidence
  before issuing flight authority. A lost reply is retried from the journal.
  Mission Control reads a cached sample and cannot advance the watch.
  """
  use GenServer
  alias Loom.{Ring, RingHost, Flight, Mass, RingLine}

  def start_link(opts), do: GenServer.start_link(__MODULE__, opts)

  @doc "Load the term vocabulary before opening either safe binary checkpoint."
  @spec prepare() :: :ok
  def prepare do
    Enum.each(
      [
        ActorSync.World,
        RingLine,
        Loom.RingProduction,
        Loom.TrussTraffic,
        Loom.TrussTraffic.Job,
        Loom.MagnetWorks,
        Loom.MagnetWorks.Pack,
        Loom.TrussDispatch,
        Loom.TrussDispatch.Truss,
        Loom.Radio.Call,
        Loom.Radio,
        Ring,
        RingHost,
        Ring.Crew,
        Ring.Call,
        Loom.Vehicle,
        Mass,
        Loom.FuelTank,
        Loom.Radio.Frequency,
        Loom.Radio.Receiver
      ],
      &Code.ensure_loaded!/1
    )
  end

  @doc "Last observed freight state, or nil while the station is unavailable."
  @spec read() :: map() | nil
  def read do
    case :ets.lookup(__MODULE__, :view) do
      [{:view, t, view}] -> if System.monotonic_time(:millisecond) - t < 3000, do: view
      [] -> nil
    end
  rescue
    ArgumentError -> nil
  end

  @impl true
  def init(opts) do
    path = Keyword.fetch!(opts, :path)
    sync = Keyword.get(opts, :sync, Loom.RingSync)

    state =
      if Loom.Checkpoint.present?(path),
        do: Flight.load(path),
        else: %{ring: Ring.for_pickup(), pickup: nil}

    :ets.new(__MODULE__, [:named_table, :protected, read_concurrency: true])
    state = Map.put_new_lazy(state, :line, &RingLine.initial/0)
    state = update_in(state.line, &Map.put_new(&1, :held, %{}))
    {:ok, {path, sync, state}, {:continue, :observe}}
  end

  @impl true
  def handle_continue(:observe, state), do: handle_info(:observe, state)

  @impl true
  def handle_info(:observe, {path, sync, prior}) do
    status = ActorSync.status(sync)
    status = if sync == Loom.Sync, do: Loom.UniverseHost.local(status), else: status
    {ring, row} = sample(prior.ring, status)
    clear = is_list(row.withdrawal_m) and ring.installed[1] == Ring.part()

    {line, projection} =
      if Map.has_key?(prior.line, :first) do
        visit = service(prior.line, status, sync)

        {line, view} =
          Loom.RingProduction.observe(prior.line, status, visit, &ready?(sync, &1, &2))

        if sync == Loom.Sync and Map.has_key?(line, :traffic) do
          world = Loom.Watch.read()
          orders = Loom.MobileService.order(world)
          if orders == "", do: {line, view}, else: {Map.put(line, :suppliers, orders), view}
        else
          {line, view}
        end
      else
        {legacy, view} = Loom.OldTown.observe(prior.line, status, clear)

        if clear and legacy.steps[-7] > 5,
          do: Loom.RingProduction.observe(legacy, status),
          else: {legacy, view}
      end

    pickup =
      if row.order == "secured/" <> Ring.grant(1) and is_nil(prior.pickup),
        do: %{at: row.at, pads: row.pads, burn_g: row.burn_g},
        else: prior.pickup

    next = %{ring: ring, pickup: pickup, line: line}

    if next != prior do
      Flight.save(path, next)

      if sync == Loom.Sync && line[:receipts] && line.receipts != prior.line[:receipts] do
        added = Map.drop(line.receipts, Map.keys(prior.line[:receipts] || %{}))
        if map_size(added) > 0, do: GenServer.cast(Loom.Watch, {:installed, added})
      end
    end

    view =
      Map.merge(row, %{pickup: pickup, log: ring.log, pending: ring.pending, line: projection})

    :ets.insert(__MODULE__, {:view, System.monotonic_time(:millisecond), view})
    dispatch(ring, row, sync)

    target =
      if Map.has_key?(line, :first),
        do: Loom.RingProduction.order(line),
        else: Loom.OldTown.survey(line)

    if projection.dispatch do
      :ok =
        ActorSync.put_fields(sync, Loom.OldTown.id(), %{"order" => Loom.OldTown.visit()})
    end

    if status.entities[RingLine.id()]["fields"]["order"] != target do
      :ok = ActorSync.put_fields(sync, RingLine.id(), %{"order" => target})
    end

    Process.send_after(self(), :observe, 200)
    {:noreply, {path, sync, next}}
  end

  defp ready?(Loom.Sync, lane, i) do
    bed = Loom.TrussBeds.bed(lane)
    team = Loom.TrussBeds.team(bed)
    roster = Loom.Watch.read().rim_drones

    crew =
      for j <- 1..8,
          do:
            roster[8100 + 10 * team + j] || Loom.RimDrone.new(team, j, Mass.kg(83 + 3 * (j - 1)))

    match?(
      {:locked, _},
      Loom.RimDrone.dispatch(
        crew,
        i + 24,
        List.duplicate(Loom.TrussBeds.allowance(bed), 8)
      )
    )
  end

  defp ready?(_, _, _), do: true

  # Only a stopped, unloaded frame in the shared universe can surrender a shoe.
  defp service(%{traffic: _} = line, status, Loom.Sync) do
    id = RingLine.id()
    fields = status.entities[id]["fields"]

    with :physics <- status.owners[id],
         true <- fields["order"] == Loom.RingProduction.order(line),
         text when is_binary(text) <- Loom.YardPacket.expand(fields["progress"]),
         :ok <-
           if(String.contains?(text, ";B2"),
             do: GenServer.call(Loom.Watch, {:tanker_receipts, text}),
             else: :ok
           ),
         homes when homes != [] <-
           Loom.TrussTraffic.home_reports(line, text) ++ Loom.MagnetWorks.home_reports(line, text) do
      reports =
        for {i, bed} <- homes,
            {loads, _} = packet = Loom.RimVisit.evidence(text, i, bed) || {nil, nil},
            is_list(loads),
            do: {i, bed, packet}

      active = Loom.Watch.read().relief

      if active && active.active &&
           not Enum.any?(reports, fn {i, b, _} -> {i, b} == {active.pitch, active.bed} end) do
        line[:visit]
      else
        GenServer.call(Loom.Watch, {:rim_arrivals, reports})
      end
    else
      _ -> line[:visit]
    end
  end

  defp service(line, status, Loom.Sync) do
    id = RingLine.id()
    fields = status.entities[id]["fields"]

    with :physics <- status.owners[id],
         {i, -1} <- get_in(line, [:runs, 1]),
         true <- Map.has_key?(line.receipts, {i, -1}),
         true <- fields["order"] == Loom.RingProduction.order(line),
         text when is_binary(text) <- Loom.YardPacket.expand(fields["progress"]),
         true <-
           Enum.any?(
             String.split(String.replace_prefix(text, "F2|", ""), ";"),
             &String.starts_with?(&1, ["+1,#{i},-1,14,0,0,", "1,#{i},-1,14,0,0,"])
           ),
         {_, _} = evidence <- Loom.RimVisit.evidence(text, i) do
      GenServer.call(Loom.Watch, {:rim_visit, i, evidence})
    else
      _ -> line[:visit]
    end
  end

  defp service(_, _, _), do: nil

  @doc "Project one authoritative observation. Used by both the service and workstation."
  @spec sample(Ring.t(), map()) :: {Ring.t(), map()}
  def sample(prior, status) do
    e = status.entities[RingHost.id()]
    owner = status.owners[RingHost.id()]
    at = div(status.at, 1000)

    ring =
      if owner == :physics and prior.log == [] and is_nil(prior.pending),
        do: Ring.start(prior, at),
        else: prior

    ring = Ring.advance(ring, at)
    order = e["fields"]["order"]
    progress = e["fields"]["progress"]

    {step, reading, ring} =
      case RingHost.meters(progress) do
        :invalid -> {"hold", [], ring}
        {leg, values} -> {leg, values, Ring.meter(ring, values)}
      end

    ring =
      case order do
        "installed/" <> tag -> ring |> Ring.secured(tag) |> Ring.accept(tag)
        "secured/" <> tag -> Ring.secured(ring, tag)
        _ -> Ring.secured(ring, order)
      end

    cleared = RingHost.withdrawal(progress)
    pads = RingHost.pads(progress)
    locks = Enum.count(pads, &match?([_, 3, 3500 | _], &1))
    ring = if cleared, do: Ring.clear(ring), else: ring
    m = e["motion"]

    row = %{
      at: at,
      owner: owner,
      stage: step,
      pads: pads,
      locked: locks,
      load: ring.crew.load,
      withdrawal_m: cleared,
      order: order,
      position_m: m["p"],
      speed_mps: :math.sqrt(Enum.sum(Enum.map(m["v"], &(&1 * &1)))),
      fuel_g:
        for(
          i <- 1..8,
          do: ring.crew.members["r8-dt-#{i}"] |> Loom.Vehicle.fuel() |> Mass.to_grams()
        ),
      burn_g: Enum.map(reading, &Mass.to_grams/1),
      installed: ring.installed,
      speaking: if(ring.pending, do: ring.pending.words),
      last_heard: if(ring.log != [], do: hd(ring.log).words)
    }

    {ring, row}
  end

  @doc "Publish a journalled instruction only at the two allowed handoffs."
  @spec dispatch(Ring.t(), map(), atom()) :: :ok
  def dispatch(ring, row, sync) do
    target = Ring.instruction(ring)

    if (row.order == "waiting" and target != "waiting") or
         (row.order == "secured/" <> Ring.grant(1) and target == Ring.grant(1) and
            row.stage == "9" and row.locked == 8) do
      :ok = ActorSync.put_fields(sync, RingHost.id(), %{"order" => target})
    end

    :ok
  end
end
