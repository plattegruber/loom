defmodule Loom.Expeditions do
  @moduledoc """
  One statistical expedition pool. The first observation is conditioned on 07
  crossing the approach boundary. Later arrivals wait until the first lane
  trial is complete. No distant vessel has a process or a physics lease.
  """
  @total 20_000

  def count(entities) do
    local = Enum.count(entities, fn {_, row} -> row["type"] == "dredger" end)
    %{total: @total, away: @total - local, local: local}
  end
end

defmodule Loom.Return do
  @moduledoc """
  Resident pilot directive for the single admitted return. ActorSync's
  durable row is the checkpoint, including the reservation, the separately
  identified catch, cumulative engine meter and last granted pose. A view
  may read that row but cannot create a visit or advance it.
  """
  use GenServer
  @key "dredger-07"
  @visit "D07-0001"
  @hold [-91.0, 1050.0, 55.0]
  @ice %{id: "ICE-0001", variant: "SplitKeel", mass_kg: 146_631.491}
  @capacity 50_000
  @dry 50_000
  @lip 266.67

  def start_link(opts), do: GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  @impl true
  def init(_) do
    :ok = admit(Loom.Sync)
    {:ok, @visit}
  end

  # Sole writer at admission. Recover the whole existing entity on restart.
  def admit(sync) do
    row = ActorSync.status(sync).entities[@key]

    bp =
      if row do
        {@visit, fuel, _} = decode(row["fields"]["dispatch"])
        div(fuel, 5)
      else
        :rand.uniform(1001) + 999
      end

    {:ok, reserved} = GenServer.call(Loom.Watch, {:reserve_stern, @visit, bp})

    case row do
      nil ->
        ActorSync.put(sync, initial(System.system_time(:millisecond), reserved))

      %{"type" => "dredger", "fields" => %{"dispatch" => order}} ->
        {@visit, issued, _} = decode(order)
        true = issued == reserved * 5
        :ok
    end
  end

  def initial(at, bp) when bp in 1000..2000 do
    fuel = div(bp * @capacity, 10_000)

    %{
      "entity_id" => @key,
      "type" => "dredger",
      "group" => @key,
      "fields" => %{"dispatch" => dispatch(fuel, "approach"), "meter" => 0.0},
      "motion" => %{
        "at" => at,
        "frame" => "world",
        "origin" => 0,
        "p" => [-91.0, 61466.67, 55.0],
        "v" => [0.0, -60.0, 0.0],
        "q" => [0.0, 0.0, 1.0, 0.0],
        "w" => [0.0, 0.0, 0.0],
        "sleeping" => false
      }
    }
  end

  defp dispatch(fuel, phase),
    do: Enum.join([@visit, @ice.variant, @ice.id, fuel, "Stern", 1050, phase], "/")

  defp decode(order) do
    [@visit, "SplitKeel", "ICE-0001", fuel, "Stern", "1050", phase] = String.split(order, "/")
    true = phase in ["approach", "holding"]
    {@visit, String.to_integer(fuel), phase}
  end

  defp norm2(v), do: Enum.sum(Enum.map(v, &(&1 * &1)))

  defp settled?(m) do
    delta = Enum.zip_with(m["p"], @hold, &Kernel.-/2)

    norm2(delta) < 0.25 * 0.25 and norm2(m["v"]) < 0.04 * 0.04 and
      norm2(m["w"]) < 0.007 * 0.007 and abs(Enum.at(m["q"], 2)) > 0.99995
  end

  # ActorSync commits the changed instruction and the event receipt together.
  # Never turn a stop into a handoff, or grant the tug permission through the lip.
  def report(d, %{"name" => "on_station", "at" => at, "args" => %{"visit" => @visit}}, :live) do
    row = d.entities[@key]
    {@visit, fuel, phase} = decode(row["fields"]["dispatch"])
    m = row["motion"]

    if phase == "approach" and match?(%{seq: seq} when seq > 0, d.grants[@key]) and
         abs(at - m["at"]) <= 700 and settled?(m) do
      {:patch, %{"dispatch" => dispatch(fuel, "holding")}, "confirmed"}
    else
      {d, "hold"}
    end
  end

  def report(d, _, _), do: {d, "hold"}

  def survey(%{entities: %{@key => row} = all, owners: owners}) do
    {id, fuel, phase} = decode(row["fields"]["dispatch"])
    m = row["motion"]
    [_, y, _] = m["p"]
    speed = :math.sqrt(norm2(m["v"]))
    burned = row["fields"]["meter"]
    left = max(0.0, fuel - burned)
    distance = y - @lip

    status =
      cond do
        owners[@key] != :physics -> "Flight held"
        phase == "holding" -> "Holding at the stern"
        y > 60400 -> "Under sail"
        y > 56000 -> "Reeling in the sail"
        speed < 0.05 -> "Confirming stop"
        speed < 59.99 -> "Braking"
        true -> "Coasting"
      end

    %{
      visit: id,
      ice: @ice,
      fuel: left,
      capacity: @capacity,
      initial: fuel,
      used: burned,
      mass: @dry + left + @ice.mass_kg,
      phase: phase,
      status: status,
      distance: distance,
      remaining: max(0.0, y - 1050),
      speed: speed,
      fleet: Loom.Expeditions.count(all),
      physics: owners[@key] == :physics,
      position: m["p"],
      velocity: m["v"],
      at: m["at"]
    }
  end

  def survey(_), do: nil
end
