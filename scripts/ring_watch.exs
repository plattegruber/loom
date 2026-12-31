alias Loom.{Ring, RingHost, Mass}
Application.ensure_all_started(:actor_sync)
dir = System.fetch_env!("RING_DIR")
flight = Path.join(dir, "flight")
journal = Path.join(dir, "foreman")
opts = RingHost.options(flight, System.fetch_env!("ACTOR_SYNC_KEY"))

for mod <- [
      ActorSync.World,
      Ring,
      RingHost,
      Ring.Crew,
      Ring.Call,
      Loom.Vehicle,
      Loom.Mass,
      Loom.FuelTank,
      Loom.Radio.Frequency,
      Loom.Radio.Receiver
    ] do
  Code.ensure_loaded!(mod)
end

:ok = File.mkdir_p(dir)
initial = if File.exists?(journal), do: Loom.Flight.load(journal), else: Ring.new()
{:ok, _} = ActorSync.start_link(opts)
File.write!(Path.join(dir, "ready"), "ring-eight")

Stream.interval(200)
|> Enum.reduce_while({initial, nil}, fn _, {prior, prev} ->
  status = ActorSync.status(Loom.RingSync)
  e = status.entities[RingHost.id()]
  owner = status.owners[RingHost.id()]
  at = div(status.at, 1000)

  s =
    if owner == :physics and prior.log == [] and is_nil(prior.pending),
      do: Ring.start(prior, at),
      else: prior

  s = Ring.advance(s, at)
  order = e["fields"]["order"]

  {step, reading, s} =
    case RingHost.meters(e["fields"]["progress"]) do
      :invalid -> {"hold", [], s}
      {leg, values} -> {leg, values, Ring.meter(s, values)}
    end

  s =
    case order do
      "installed/" <> tag -> Ring.accept(s, tag)
      _ -> s
    end

  cleared = RingHost.withdrawal(e["fields"]["progress"])
  s = if cleared, do: Ring.clear(s), else: s
  if s != prior or is_nil(prev), do: Loom.Flight.save(journal, s)

  if order == "waiting" and Ring.instruction(s) != "waiting" do
    :ok = ActorSync.put_fields(Loom.RingSync, RingHost.id(), %{"order" => Ring.instruction(s)})
  end

  m = e["motion"]
  now = {at, step, order, owner}

  if now != prev do
    row = %{
      at: at,
      owner: owner,
      stage: step,
      withdrawal_m: cleared,
      order: order,
      position_m: m["p"],
      speed_mps: :math.sqrt(Enum.sum(Enum.map(m["v"], &(&1 * &1)))),
      burn_g: Enum.map(reading, &Mass.to_grams/1),
      installed: s.installed,
      speaking: if(s.pending, do: s.pending.words),
      last_heard: if(s.log != [], do: hd(s.log).words)
    }

    line = Jason.encode!(row)
    IO.puts(line)
    File.write!(Path.join(dir, "events.jsonl"), line <> "\n", [:append])

    if owner == :physics and step == "7" and s.installed[1] == Ring.part() and is_list(cleared),
      do: File.write!(Path.join(dir, "done"), line)

    if owner == :physics and step == "1", do: File.write!(Path.join(dir, "lifted"), line)
  end

  if File.exists?(Path.join(dir, "stop")), do: {:halt, s}, else: {:cont, {s, now}}
end)
