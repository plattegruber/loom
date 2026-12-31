# Follow a parcel through a fuel stop

[Decisions](decisions.md) · [Skiff](../lib/loom/skiff.ex) · [Mail rules](../lib/loom/post.ex) · [Fuel rules](../lib/loom/propellant.ex)

A Skiff receives instructions to collect P1-0042 at A and deliver it to B. The sender’s motive stays at dispatch. Assigning a job adds no mass. Pickup removes the parcel from A, places it in the hold and records the time on the delivery.

Low fuel changes the Skiff’s activity. The delivery and parcel stay in place. Argosy checks compatible lanes and stock. A physical docking report starts the transfer. Clearance ends the visit. Once the parcel reaches B, a receipt keeps both timestamps while the next job starts.

| Question | Authority |
| --- | --- |
| Who is here? | Universe roster, posts, expedition and maintenance team |
| What does Argosy control? | Supply, gauge, batches, intake, refinery and berth policy |
| What has the courier promised? | current_delivery.directive |
| What is aboard? | cargo.payload and vehicle.tank.remaining |
| Why is it waiting? | activity.request plus the berth register and gauge |
| Where did it park last time? | pilot.last_berth |
| Which way should it face at the rack? | pilot.rack_approach |
| Has it finished? | last_receipt and the destination tray |

Loom.Watch serializes decisions. One visit holds the reservation. The register projects those visits into a common view. Skiffs, maintenance workers and the Dredger supply eligible lanes and the mass they require. The register compares exact gram totals.

Maintenance machines keep their own work orders. Dredger 07 reconstructs its vehicle from dispatch, transferred fuel and the ActorSync engine meter. Ice release changes cargo mass. The Argosy tank bank keeps its own identity and uses the shared tank component.

## Vehicle queries

```elixir
alias Loom.{Skiff, Vehicle}

fuel = Vehicle.fuel(ship.vehicle)
needed = Vehicle.fuel_needed(ship.vehicle)
aboard = Skiff.mass(ship)
```

All three return mass values. The first two are independent of the kind of ship. The last asks which cargo is aboard, then passes that mass to `Vehicle.mass/2`. An empty hold supplies zero explicitly. The dashboard can call `Mass.to_kg(aboard)`.

## Units

```elixir
alias Loom.{FuelTank, Mass, Pump}
tank = FuelTank.new(Mass.kg(200), Mass.grams(128_250))
pump = Pump.new(Mass.kg(2))
amount = Pump.amount(pump, 10, FuelTank.space(tank), Mass.kg(80))
Mass.to_kg(FuelTank.credit(tank, amount).remaining)
# 148.25
```

Constructors reject negative masses before rounding. Exact grams require integers. A pump requires positive flow. The meter tracks total consumption even when remaining fuel reaches zero. Emergency mobility cannot create debt against a future fill.

Typespecs describe contracts for readers and static analysis. Elixir does not check every call against its spec at compile time. Use the constructors and domain operations for runtime validation. Direct struct writes can bypass those checks.

## Recovery

[Snapshot](../lib/loom/snapshot.ex) translates the v1 watch document into components, retaining the legacy field names on disk for rollback. An old save seeds rack approach from the previous berth once. New saves keep it separate. A previous delivery receipt may lack a pickup time. The historical 12 kg fallback applies only to parcels already collected before manifests existed.

The flight checkpoint retains the ActorSync types, field order and visit tokens. Only [Timetable](../lib/loom/timetable.ex) estimates route burn from hull number. On the live watch, a connected pump can continue with Unreal offline. The lane stays reserved until physical clearance.

Run `mix check` for the [component invariants](../test/domain_test.exs), [custody tests](../test/post_test.exs) and [recovery tests](../test/quay_recovery_test.exs).
