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
  @spec read(GenServer.server()) :: Argosy.t()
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
    world = path |> Snapshot.load!(now) |> Argosy.advance(now)
    Snapshot.save!(path, world)
    if Keyword.get(opts, :automatic, true), do: schedule()
    {:ok, %{world: world, path: path, clock: clock}}
  end

  @impl true
  def handle_call(:read, _from, state), do: {:reply, state.world, state}
  def handle_call(:tick, _from, state), do: {:reply, :ok, advance(state)}

  def handle_call({:batch, number, amount}, _from, state) do
    now = state.clock.()
    world = Argosy.advance(state.world, now)

    case Argosy.receive_batch(world, number, amount, now) do
      {:ok, delivered} -> {:reply, :ok, commit(state, delivered)}
      {:error, _} = error -> {:reply, error, commit(state, world)}
    end
  end

  @impl true
  def handle_info(:tick, state) do
    next = advance(state)
    schedule()
    {:noreply, next}
  end

  defp schedule, do: Process.send_after(self(), :tick, 1_000)
  defp advance(state), do: commit(state, Argosy.advance(state.world, state.clock.()))
  defp commit(%{world: world} = state, world), do: state

  defp commit(state, world) do
    Snapshot.save!(state.path, world)
    %{state | world: world}
  end
end
