alias Loom.{Ring, RingHost, RingWatch}
Application.ensure_all_started(:actor_sync)
dir = System.fetch_env!("RING_DIR")
flight = Path.join(dir, "flight")
journal = Path.join(dir, "foreman")
opts = RingHost.options(flight, System.fetch_env!("ACTOR_SYNC_KEY"))

RingWatch.prepare()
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
  {s, row} = RingWatch.sample(prior, ActorSync.status(Loom.RingSync))
  if s != prior or is_nil(prev), do: Loom.Flight.save(journal, s)
  %{owner: owner, stage: step, locked: locks, withdrawal_m: cleared} = row
  now = {row.at, step, row.order, owner, locks}

  if now != prev do
    line = Jason.encode!(row)
    IO.puts(line)
    File.write!(Path.join(dir, "events.jsonl"), line <> "\n", [:append])

    if owner == :physics and step == "7" and s.installed[1] == Ring.part() and is_list(cleared),
      do: File.write!(Path.join(dir, "done"), line)

    if owner == :physics and step == "1", do: File.write!(Path.join(dir, "lifted"), line)
    if owner == :physics and locks in 1..7, do: File.write!(Path.join(dir, "partial"), line)

    if owner == :physics and step == "0" and Enum.at(row.position_m, 2) > 24,
      do: File.write!(Path.join(dir, "airborne"), line)
  end

  RingWatch.dispatch(s, row)
  if File.exists?(Path.join(dir, "stop")), do: {:halt, s}, else: {:cont, {s, now}}
end)
