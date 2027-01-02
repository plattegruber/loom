defmodule Loom.Watch do
  @moduledoc """
  Serializes decisions for one Argosy under Loom.Supervisor. On restart the watch
  restores its last confirmed shift and processes missed deadlines before serving reads.
  """
  use GenServer
  alias Loom.{Argosy, Snapshot}

  @doc "Start a watch with a unique snapshot path and an optional Unix-seconds clock."
  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts), do: GenServer.start_link(__MODULE__, opts, Keyword.take(opts, [:name]))

  @doc "Observe the latest confirmed shift without advancing the simulation."
  @spec read(GenServer.server()) :: Loom.Universe.t()
  def read(server \\ __MODULE__), do: GenServer.call(server, :read)

  @doc "Apply due events using the configured clock. Safe to repeat at the same instant."
  @spec tick(GenServer.server()) :: :ok
  def tick(server \\ __MODULE__), do: GenServer.call(server, :tick)

  @doc "Register a numbered delivery in kg or fill to capacity after settling due transfers."
  @spec receive_batch(GenServer.server(), pos_integer(), pos_integer() | :to_capacity) ::
          :ok | {:error, :unexpected_batch | :invalid_quantity | :tank_full}
  def receive_batch(server \\ __MODULE__, number, amount),
    do: GenServer.call(server, {:batch, number, amount})

  @impl true
  def init(opts) do
    path = Keyword.fetch!(opts, :path)
    clock = Keyword.get(opts, :clock, fn -> System.system_time(:second) end)
    now = clock.()
    physical = Keyword.get(opts, :physical, false)
    loaded = Snapshot.load!(path, now)
    equipped = if opts[:tank_bank], do: Loom.Tank.commission(loaded), else: loaded
    world = equipped |> Loom.Refinery.book() |> step(now, physical)
    Snapshot.save!(path, world)
    Loom.ActorLog.record(path, loaded, world, now)
    if Keyword.get(opts, :automatic, true), do: schedule()
    {:ok, %{world: world, path: path, clock: clock, physical: physical}}
  end

  @impl true
  def handle_call(:read, _from, state), do: {:reply, state.world, state}
  def handle_call(:tick, _from, state), do: {:reply, :ok, advance(state)}

  def handle_call({:batch, number, amount}, _from, state) do
    now = state.clock.()
    world = step(state.world, now, state.physical)

    case Argosy.receive_batch(world, number, amount, now) do
      {:ok, delivered} ->
        {:reply, :ok,
         commit(state, if(state.physical, do: Loom.Flight.hold(delivered), else: delivered))}

      {:error, _} = error ->
        {:reply, error, commit(state, world)}
    end
  end

  # The stern is independent of H01..H06. Persist the draw with the
  # reservation first so failing between the two stores cannot reroll it.
  def handle_call({:reserve_stern, visit, bp}, _, state) when bp in 1000..2000 do
    case state.world.argosy.stern do
      nil ->
        slot = %{"visit" => visit, "entry_bp" => bp, "closed" => true, "stopped" => false}

        w =
          put_in(state.world.argosy.stern, slot).world
          |> Loom.Universe.transmit(
            nil,
            "Dredger 07",
            "Ice secured. Requesting the stern approach."
          )
          |> Loom.Universe.transmit(
            nil,
            "Argosy",
            "07, approach reserved. Intake closed. Stop 783 m short and retain the catch."
          )

        {:reply, {:ok, bp}, commit(state, w)}

      %{"visit" => ^visit, "entry_bp" => saved} ->
        {:reply, {:ok, saved}, state}

      _ ->
        {:reply, :occupied, state}
    end
  end

  def handle_call({:stern_stop, visit}, from, state),
    do: handle_call({:stern_stage, visit, "holding", nil}, from, state)

  # The committed dispatch is the recovery record. Materialize it once even
  # if a process died after acknowledging the event but before this projection.
  def handle_call({:stern_stage, visit, phase, ice}, _, state) do
    w = state.world
    steps = ~w(approach holding inbound cleared drifting accepted clear)
    rank = fn stage -> Enum.find_index(steps, &(&1 == stage)) end
    slot = w.argosy.stern

    if slot && slot["visit"] == visit && phase in steps &&
         rank.(phase) > rank.(slot["phase"] || "approach") do
      slot =
        Map.merge(slot, %{
          "stopped" => true,
          "phase" => phase,
          "closed" => phase in ["holding", "accepted", "clear"],
          "reserved" => phase != "clear"
        })

      w = put_in(w.argosy.stern, slot)

      w =
        if phase in ["accepted", "clear"] and !Map.has_key?(w.argosy.raw_ice, ice.id) do
          lot = %{
            "id" => ice.id,
            "visit" => visit,
            "variant" => ice.variant,
            "name" => ice.name,
            "revision" => "E",
            "mass_kg" => ice.mass_kg,
            "recoverable" => ice.recoverable,
            "accepted_at" => ice.accepted_at,
            "state" => "raw"
          }

          put_in(w.argosy.raw_ice[ice.id], lot)
          |> Loom.Universe.transmit(
            nil,
            "Argosy",
            "#{ice.name} received. Raw ice only. No fuel credited."
          )
          |> Loom.Refinery.book()
          |> step(state.clock.(), state.physical)
        else
          w
        end

      w =
        case phase do
          "holding" ->
            Loom.Universe.transmit(
              w,
              nil,
              "Dredger 07",
              "Holding outside the stern. Catch secured."
            )

          "inbound" ->
            Loom.Universe.transmit(
              w,
              nil,
              "Argosy",
              "07, corridor clear. Approach at 1.65 metres per second."
            )

          "cleared" ->
            Loom.Universe.transmit(
              w,
              nil,
              "Argosy",
              "Alignment confirmed. Release at the mark, then brake."
            )

          "drifting" ->
            Loom.Universe.transmit(w, nil, "Dredger 07", "Shoes clear. Fragment in free flight.")

          "clear" ->
            Loom.Universe.transmit(w, nil, "Dredger 07", "Clear of the stern. Holding off axis.")

          _ ->
            w
        end

      {:reply, :ok, commit(state, w)}
    else
      {:reply, :ok, state}
    end
  end

  def handle_call(:close_proof_rack, _, %{physical: true} = state) do
    {:reply, :ok, commit(state, Loom.Maintenance.decommission(state.world))}
  end

  def handle_call({:works, k, tag, m, entities}, _, %{physical: true} = state) do
    t = state.clock.()
    w = state.world |> Loom.Maintenance.meter(entities) |> Loom.Flight.advance(t)

    case Loom.Maintenance.confirm(w, k, tag, m, t) do
      {:ok, next} -> {:reply, :confirmed, commit(state, next)}
      :hold -> {:reply, :hold, commit(state, w)}
    end
  end

  def handle_call({:tanker_receipts, text}, _, state) do
    world = Loom.MobileService.observe(state.world, text, state.clock.())
    {:reply, :ok, commit(state, world)}
  end

  def handle_call({:rim_arrivals, reports}, _from, state) do
    {w, result} = Loom.RimVisit.arrivals(state.world, reports, state.clock.())
    {:reply, result, commit(state, w)}
  end

  def handle_call({:rim_visit, pitch, packet}, _from, state) do
    {w, tag} = Loom.RimVisit.step(state.world, pitch, packet, state.clock.())
    {:reply, tag, commit(state, w)}
  end

  def handle_call({:works_meters, entities}, _, %{physical: true} = state) do
    w =
      state.world |> Loom.Maintenance.meter(entities) |> Loom.Maintenance.advance(state.clock.())

    {:reply, :ok, commit(state, w)}
  end

  def handle_call({:meters, readings, positions}, from, %{physical: true} = state) do
    world =
      state.world
      |> Map.update!(:air, &Loom.Radio.survey(&1, positions))
      |> Loom.QuayRadio.hail_drones()

    handle_call({:meters, readings}, from, commit(state, world))
  end

  def handle_call({:meters, readings}, _from, %{physical: true} = state) do
    t = state.clock.()
    w = state.world |> Loom.Propellant.meter(readings, t) |> Loom.Flight.advance(t)
    {:reply, :ok, commit(state, w)}
  end

  def handle_call({:test_low, id}, _from, %{physical: true} = state) do
    case Loom.Propellant.test_low(state.world, id, state.clock.()) do
      {:ok, w} -> {:reply, :ok, commit(state, w)}
      :hold -> {:reply, :hold, state}
    end
  end

  def handle_call({:flying, flying}, _, %{physical: true} = state) do
    {:reply, :ok, commit(state, Loom.Flight.witness(state.world, flying, state.clock.()))}
  end

  def handle_call({:beam, tug, owner}, _, state) do
    w = Loom.Beam.observe(state.world, tug, owner, state.clock.())
    {:reply, w, commit(state, w)}
  end

  def handle_call({:service, visit, step, motion}, _, %{physical: true} = state) do
    case Loom.Service.confirm(state.world, visit, step, motion, state.clock.()) do
      {:ok, w} -> {:reply, :confirmed, commit(state, w)}
      :hold -> {:reply, :hold, state}
    end
  end

  def handle_call({:flight, tag, name}, _from, %{physical: true} = state) do
    state = advance(state)

    case Loom.Flight.settle(state.world, tag, name, state.clock.()) do
      {:ok, w} -> {:reply, :confirmed, commit(state, w)}
      :hold -> {:reply, :hold, state}
    end
  end

  defp step(world, now, true), do: Loom.Flight.advance(world, now)
  defp step(world, now, false), do: Loom.Timetable.advance(world, now)
  @impl true
  def handle_cast({:installed, receipts}, state) do
    Loom.ActorLog.installed(state.path, receipts)
    {:noreply, state}
  end

  @impl true
  def handle_info(:tick, state) do
    next = advance(state)
    schedule()
    {:noreply, next}
  end

  defp schedule, do: Process.send_after(self(), :tick, 1_000)
  defp advance(state), do: commit(state, step(state.world, state.clock.(), state.physical))
  defp commit(%{world: world} = state, world), do: state

  defp commit(state, world) do
    Snapshot.save!(state.path, world)
    Loom.ActorLog.record(state.path, state.world, world, state.clock.())
    %{state | world: world}
  end
end
