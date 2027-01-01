# MIX_ENV=test mix run --no-start scripts/tender_trial.exs watch/argosy.json [...]
# Reads existing snapshots only. No Watch, flight authority or writes.
alias Loom.{Argosy, Mass, Propellant, Snapshot, Tender}
paths = System.argv()
if paths == [], do: raise("pass at least one existing argosy.json snapshot")
IO.puts("watch,capacity_kg,policy,eligible,crews,pilots,cargo_kg,pump_seconds,beds")

for path <- paths do
  true = File.regular?(path)
  world = Snapshot.load!(path, 0)
  away = world.relief && world.relief.active
  spare = Argosy.spare_stock(world)

  for capacity <- [250, 500, 1000, 1500, 2000], policy <- [:next_duty, :full] do
    limit = Mass.lesser(spare, Mass.kg(capacity))
    plan = Tender.quote(world.rim_drones, away, limit, Propellant.pump(), policy)
    beds = Enum.map_join(plan.stops, " ", &to_string(&1.bed))
    watch = path |> Path.dirname() |> Path.basename() |> String.replace(",", "_")

    IO.puts(
      Enum.join(
        [
          watch,
          capacity,
          policy,
          plan.eligible,
          length(plan.stops),
          plan.pilots,
          Mass.to_kg(plan.amount),
          plan.seconds,
          beds
        ],
        ","
      )
    )
  end
end
