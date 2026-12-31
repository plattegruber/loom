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

initial =
  cond do
    File.exists?(journal) -> Loom.Flight.load(journal)
    System.get_env("RING_PICKUP") == "1" -> Ring.for_pickup()
    true -> Ring.new()
  end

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
      "installed/" <> tag -> s |> Ring.secured(tag) |> Ring.accept(tag)
      "secured/" <> tag -> Ring.secured(s, tag)
      _ -> Ring.secured(s, order)
    end

  cleared = RingHost.withdrawal(e["fields"]["progress"])
  pads = RingHost.pads(e["fields"]["progress"])
  locks = Enum.count(pads, &match?([_, 3, 3500 | _], &1))
  s = if cleared, do: Ring.clear(s), else: s
  if s != prior or is_nil(prev), do: Loom.Flight.save(journal, s)

  if order == "waiting" and Ring.instruction(s) != "waiting" do
    :ok = ActorSync.put_fields(Loom.RingSync, RingHost.id(), %{"order" => Ring.instruction(s)})
  end

  m = e["motion"]
  now = {at, step, order, owner, locks}

  if now != prev do
    row = %{
      at: at,
      owner: owner,
      stage: step,
      pads: pads,
      locked: locks,
      load: s.crew.load,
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
    if owner == :physics and locks in 1..7, do: File.write!(Path.join(dir, "partial"), line)

    if owner == :physics and step == "0" and Enum.at(m["p"], 2) > 24,
      do: File.write!(Path.join(dir, "airborne"), line)
  end

  # Hold the rack through the journal write and audit row, even when the
  # simulator runs faster than the observer. A restart may repeat this grant.
  if order == "secured/" <> Ring.grant(1) and Ring.instruction(s) == Ring.grant(1) and
       step == "9" and locks == 8 do
    :ok = ActorSync.put_fields(Loom.RingSync, RingHost.id(), %{"order" => Ring.grant(1)})
  end

  if File.exists?(Path.join(dir, "stop")), do: {:halt, s}, else: {:cont, {s, now}}
end)
