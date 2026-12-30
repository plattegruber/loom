# Loom decision log

[Engineering principles](../README.md) · [First broadcast roadmap](https://loom.voyage/roadmap/) · [Step 6A proposal](plans/6a-dredger.md)

Start here when a change crosses Loom, ActorSync, Unreal or a flight library. This is the shared record for the live universe. The recorded-day films and the operations in the live watch can have different implementations.

## Who decides what?

| Question | Owner | Boundary |
| --- | --- | --- |
| Why take a job, go home or request fuel? | The relevant actor in Loom | A Skiff receives an order and a parcel identity. It need not know the sender’s motive. |
| Who gets a hangar, and when? | Argosy in Loom | The watch serializes claims against its register and fuel stock. An ETA cannot free a lane. |
| How does the ship fly the authorized route? | The individual pilot in Unreal | Chooses maneuvers, approach, braking, alignment and hold. Skiffs and Dredgers fly independently. |
| How do free DT-01s approach together? | FlightWeave, called by the swarm controller | Coordinates guidance and may match members to permitted sockets within a commissioned job. |
| Who chooses which engines fire? | The active pilot uses JetSelect | Unreal applies the result and measures actual motion and propellant use. |
| Who proves contact or clearance? | Unreal while it holds physics authority | A fresh physical report is evidence. Loom checks the visit and commits the outcome once. |
| Who owns fuel, parcel custody and lasting receipts? | Loom | Unreal reports motion and cumulative burn. Loom settles the debit and pumps against assigned stock. |
| How does control move between processes? | ActorSync | Carries grants, checkpoints and reports. The protocol does not decide that a job succeeded. |
| Can a camera change an outcome? | No | The Director and flight map observe. Explicit operator commands are separate, named actions. |

## Accepted decisions

### 001 · A reservation survives the renderer

**Accepted 2026-12-30 · First Contact.** Ships must be able to wait for a physical fact even when the process that can observe it is offline.

A reservation belongs to Loom. When Unreal loses authority, protect the uncertain lane and hold unconfirmed motion at the last accepted checkpoint. Confirmed stationary operations such as pumping may continue. An old position, a deadline or a rendered animation cannot prove a new arrival. Resume from validated state under a fresh grant. If a safe continuation cannot be established, keep the hold.

Use a stable operation ID across retries. Acknowledgement loss must leave one durable outcome. Recreating an Unreal actor or retaining its visible rig cannot confer ownership. A persistent identity does not require a dedicated Elixir process.

**Evidence.** [Flight reports](../lib/loom/flight.ex) · [Berth register](../lib/loom/berth_register.ex) · [Loaded Skiff recovery](../test/quay_recovery_test.exs) · [Pump accounting](../test/propellant_test.exs). Revisit when a second physics host can actually take over an active maneuver.

### 002 · FlightWeave coordinates free drones

**Accepted 2026-12-30 · Flight ownership.** An individual ship already has a pilot, a destination and a reservation. The extra problem a swarm must solve is how to approach together without competing for the same space.

Keep Skiffs and Dredgers on individual pilot guidance with JetSelect. A DT-01 in free flight uses its small jets only. FlightWeave can coordinate several such pilots and choose among available attachment points. Loom commissions the work and decides which resources are available. For example, choosing which drone approaches lug 3 is local guidance. Choosing which customer owns hangar 3 is Argosy’s decision.

After physical lock, disable the small jets. Only the attached main engines are eligible to move the load, under the load pilot’s JetSelect allocation. Disarm before release. The swarm manages membership and readiness. It never becomes a second pilot for the same mass.

**Consequence.** No FlightWeave dependency for Skiff routing or the 6A Dredger pilot. Support for a new library release still needs its own Unreal trial. Revisit if measured multi-ship conflicts justify a wider traffic solution. [FlightWeave](https://github.com/plattegruber/flightweave) · [JetSelect](https://github.com/plattegruber/jetselect)

### 003 · A low gauge changes the next decision

**Accepted 2026-12-30 · Fuel.** Low fuel creates a service request. A dry ship retains maneuvering authority so it can still reach safety and a pump. A diversion preserves the order and the same physical parcel. Fuel and payload contribute to mass. The simulation records cumulative measured burn, and a repeated reading cannot charge the ship twice.

A dry courier can still fly, but an empty refinery cannot supply fuel it does not have. The Skiff’s current thresholds and tank size belong to its own model. Revisit the dry-flight concession when recovery or towing exists. [Fuel rules](../lib/loom/propellant.ex) · [Postal custody](../test/post_test.exs)

## Maintaining this record

When we agree on a consequential boundary, add the next numbered entry here in the same change as the plan or implementation. Include the date, status, reason, practical consequence, evidence and what would make us reconsider. Update the table above. Keep a proposal in its plan until agreed. To change an accepted decision, link its replacement and mark the older entry superseded so the history remains readable.
