# Loom decision log

[Engineering principles](../README.md) · [First broadcast roadmap](https://loom.voyage/roadmap/) · [Step 6A proposal](plans/6a-dredger.md)

Start here when a change crosses Loom, ActorSync, Unreal or a flight library. This is the shared record for the live universe. The recorded-day films and the operations in the live watch can have different implementations.

## Who decides what?

| Question | Owner | Boundary |
| --- | --- | --- |
| What persists and who acts? | Universe and its actors | Entities keep durable identities. Components describe state or capabilities. Actors make decisions. Processes provide concurrency and supervision. See decision 009. |
| Why take a job, go home or request fuel? | The relevant actor in Loom | A Skiff receives an order and a parcel identity. It need not know the sender’s motive. |
| How far does radio reach? | Loom.Radio | Reliable among registered stations across Loom. Tuning, airtime and addressing still matter. See decision 024. |
| How does 7A handle competing loads? | The foreman and traffic controller | Pick up in parallel. Grant by pitch, hold until clear and use separate return paths. See decisions 025 and 026. |
| Who can enter freight bay 7A? | Old Town traffic control in Loom | Reserve for one crew. Exchange clearance and readback over Loom.Radio. Release on confirmed physical clearance from Unreal. See decision 023. |
| Who gets a hangar, and when? | Argosy in Loom | The watch serializes claims against its register and fuel stock. An ETA cannot free a lane. |
| How does the ship fly the authorized route? | The individual pilot in Unreal | Chooses maneuvers, approach, braking, alignment and hold. Skiffs and Dredgers fly independently. |
| How do free DT-01s approach together? | FlightWeave, called by the swarm controller | Coordinates guidance and may match members to permitted sockets within a commissioned job. |
| Can a DT-01 leave the proof team? | Loom's maintenance desk | Finish the locked test, leave one place open through the return flight and keep the other jobs independent. |
| Who signs off a maintenance order? | Unreal proves completion, Loom checks and records it | One current tag per craft. An aligned drone also needs a fresh measured main burn. |
| Who chooses which engines fire? | The active pilot uses JetSelect | Unreal applies the result and measures actual motion and propellant use. |
| What changes when cargo leaves? | Unreal pilot and physics body | Use a shared mass layout for flight control and the body. Loom commits custody from a physical report. |
| Who proves contact or clearance? | Unreal while it holds physics authority | A fresh physical report is evidence. Loom checks the visit and commits the outcome once. |
| Who owns fuel, parcel custody and lasting receipts? | Loom | Unreal reports motion and cumulative burn. Loom settles the debit and pumps against assigned stock. |
| How does control move between processes? | ActorSync | Carries grants, checkpoints and reports. The protocol does not decide that a job succeeded. |
| When does a distant Dredger need an actor? | Loom’s fleet schedule | Proximity and operational commitments govern local activity. Rendering detail follows visibility. |
| Where do the catch and beam costs go? | Argosy in Loom | Record ice, finished propellant and beam energy separately. The pilot meters its own thrust. |
| Can a camera change an outcome? | No | The Director and flight map observe. Explicit operator commands are separate, named actions. |
| What should a simulation test predict? | The actor’s rule and the obligations it creates | Vary what the actor can learn. Protect custody, authority and accounting across possible histories. See decision 015. |
| What defines Ashgrove’s construction front? | Ring Eight component handoffs and Loom’s installation record | Use native part frames and persist the occupied slots. Old Town is an independent rebuild. See decisions 016 and 022. |
| How many live worlds? | One ActorSync world, one Unreal session | Add new sites and work orders to the running universe. Keep isolated demonstrations as tests. See 019. |
| Who chooses Dredger arrivals? | Loom's expedition pool and Argosy | Independent arrivals, separate holds, one reserved stern. See 020 and 021. |
| Who advances the line? | Loom commissions cargo from its own factory. Unreal flies the load and operates the receiver. | Only the outer ring accepts jobs. A truss receipt, a finished bay and an operating ring are three separate facts. See decisions 017 and 018. |
| Who clears a magnet for pickup? | The foreman, magnet works and carrier on the common Old Town radio | Keep the carrier until home. Track the pin receipt independently. See 027. |
| Who owns the DT-01 tankers? | Argosy | Argosy allocates inventory and assigns Keel and Fork. Each tanker pilot chooses a safe place to park and requests a refill bay when empty. See 028, 029 and 030. |
| Where does a DT-01 refuel? | Its pilot | Compare heard offers with waiting and direct H02 service. Each provider controls admission. See 029 and 030. |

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

### 004 · Near vessels, distant expeditions

**Direction accepted 2026-12-30 · Step 6A.** Argosy and the eight Skiffs are nine vessels. The first local Dredger makes ten. A station, an observed contact and a granted flight body are distinct counts. Argosy persists in Loom today, with a local vessel and pilot in Unreal. [The initial ActorSync bindings](../lib/loom/flight.ex) cover Skiffs.

The distant fleet may number in the tens of thousands. Use aggregate expeditions and scheduled returns. Activate individual actors near Loom and retire them after a confirmed outbound handoff. Distant ships need no dedicated processes or full meshes. Set returning fuel once between 10% and 20% of each vessel’s capacity. Vary catch size between safe gripping limits. Preserve the sampled state through reconnects. A camera cannot summon a ship, alter traffic or reroll a catch.

**Consequences.** Keep only meaningful individual commitments in the distant fleet. A named boat may retain its identity without ticking. Revisit if long-distance interactions require exact trajectories. The proposed operating boundary, counts and tests are in [6A](plans/6a-dredger.md).

### 005 · Dredgers deliver cargo and use two sources of impulse

**Accepted 2026-12-30 · Step 6A.** The dedicated intake at Argosy’s stern receives ice. A delivery starts a separate raw lot. Argosy processes it for several days and recovers only a fraction. The Dredger can refuel and leave before that work finishes. Separate intake clearance, service berth and refinery capacity.

Individual pilots use JetSelect for engine thrust. Beam pressure on deployed mirrors contributes separately to momentum. Record propellant efficiency per vessel and beam use separately. Preserve the incoming and outgoing encounters as the priority views. [Asset direction](https://loom.voyage/asset-diary/dredger/#components) · [Processing boundary](plans/6a-dredger.md#what-passes-to-6b). Exact yields and energy ratings remain open.

### 006 · A catch changes the balance of the vehicle

**Implementation choice 2026-12-30 · Step 6A.** The tug and ice presently share one physics proxy. The hull datum and engine arms follow the mass-weighted centre. JetSelect uses the local inertia of the Chaos proxy for steering. Fuel sits at the bare tug centre for this calibration. At 5 t of fuel the loaded centre is 7.676 m forward of the datum, and the free tug centre is 2.4 m aft.

At separation preserve each piece’s world pose and give it the velocity of its own centre, including angular motion. Do not animate a jump or add an impulse on release. The first return exercises these calculations separately at three fuel levels. Physical detachment is enabled in 6A.2. Revisit the proxy inertia and the source of mass properties when separately simulated collision bodies are available.

### 007 · One grant covers both sides of the ice release

**Implemented 2026-12-30 · Step 6A.2.** A fragment cannot steer and has no new mission. It coasts as a separate Chaos body, while its state travels with the tug’s next complete ActorSync checkpoint. This avoids a frame in which a recovered pilot has both a loaded hull and a separate fragment. The receipt belongs to Argosy. Only a fresh crossing report can convert the catch to raw inventory, and a later clearance report frees the lane. The [step plan](plans/6a-dredger.md#installed-approach-and-custody-rules) lists the gates. Revisit the grant boundary when cargo needs independent steering, interest management or reassignment in flight.

### 008 · The proof team shares a call, never a fuel gauge

**Accepted 2026-12-30.** Each commissioned machine keeps a durable identity and an independent ActorSync grant. One watch keeps their orders, membership and the six-lane register consistent. Losing a renderer cannot finish a seam or clear a berth. Loom can finish a connected transfer. The team holds a single absence through the return to the rack so outbound and inbound drones cannot trade places inside one service corridor. See [maintenance acceptance](plans/6c-maintenance.md) and the two simultaneous reserve calls in the regression tests. Revisit this limit when a second independent approach is surveyed, or if the crew grows beyond three.

### 009 · Identity, capability and behavior

**Accepted 2026-12-31.** These distinctions apply to every new part of Loom.

- An **entity** has an identity that survives saves, handoffs and renderer restarts. A detachable Argosy sphere is an entity even while bolted to the ship.
- A **component** supplies state or a capability. An integral fuel tank belongs to its vehicle. A detachable sphere can also own a fuel tank component.
- An **actor** decides, receives messages or coordinates behavior. A pilot can act for a vessel. An idle sphere can retain its identity with its pilot asleep.

Choose a supervised process for an actual concurrency, serialization or isolation requirement. Never use a PID as an identity. One watch can serialize decisions for many actors. ActorSync grants and Unreal actors are also separate from process lifetime. Revisit process boundaries if contention, independent failure recovery or measured throughput calls for a split.

The universe owns the roster, posts and communications. Argosy owns the refinery, supply and berth policy. A fuel stop can interrupt the activity without replacing the delivery or changing parcel custody. The restart and delivery tests exercise that distinction.

### 010 · Mass and flow carry their units

The [domain type policy](#011--domain-types-and-actor-decisions) generalizes this first application.

**Accepted 2026-12-31.** Use one opaque mass value with explicit gram and kilogram constructors. Normalize to whole grams on entry. Capacity, remaining propellant, dry mass, engine burn and payload mass use that value. Pumps have a distinct mass-per-second rate. Exact addition prevents a rounding error from denying a caller the last available berth.

Name the units at storage and transport boundaries. Keep the v1 snapshot and ActorSync schemas compatible. [Model and recovery](domain-model.md) · [Quantity and custody tests](../test/domain_test.exs). Revisit precision when a measured use case needs subgram accounting.

### 011 · Domain types and actor decisions

**Accepted 2026-12-31.** Apply the same care to identities, time, locations, instructions, permissions, counts and state transitions as to mass and flow. Give values with different meanings distinct representations when an accidental substitution could change a decision. Give even simple counts an explicit range and validate them where they enter. A typespec documents the expectation. Constructors, pattern matching and boundary checks enforce it.

An actor decides from facts it can know. A decision can express a request. Only the owner of a resource can grant it. A physical action can be choreographed in Unreal. An animation finishing cannot settle custody, charge a tank or vacate a berth. The watch commits accepted evidence once. Derive the next action from state unless there is a promise that must survive a restart.

The Skiff exposed two costs of ignoring this rule. A corrupted count could change the next parcel identity. A display still expected a deleted transfer field and failed only during refueling. [Engineering review guide](quality.md) · [Skiff policy](../lib/loom/skiff.ex) · [Repeatable trip](../test/skiff_replay_test.exs).

Reconsider a wrapper if it rules out no actual mistake. Revisit the decision inputs if the actor gains a sensor or a new source of information. Existing save and ActorSync encodings remain boundary formats.

### 012 · Vehicle quantities and cargo ownership

**Accepted 2026-12-31.** The vehicle component answers how much fuel remains and how much would fill the tank. It combines dry mass, propellant and an explicit attached mass. The carrier knows which payloads are aboard. A Skiff can therefore answer `Skiff.mass(ship)` using its hold. The Dredger includes the catch until release. A job assignment alone adds no weight.

Return a `Mass.t()` inside the model. Convert at a display, file, radio text or ActorSync boundary. Use `Vehicle.fuel(ship.vehicle)` and `Vehicle.fuel_needed(ship.vehicle)` directly. Introduce a shared interface for carriers if an actual caller needs to handle different kinds of carriers without knowing their shape. [Vehicle](../lib/loom/vehicle.ex) · [Postal mass tests](../test/post_test.exs)

### 013 · Who knows, who grants and who moves

**Accepted 2026-12-31.** An actor may act on its own state, observations and received messages. A service may consult world truth to simulate a sensor. Return only what the actor could learn. Keep the source, observation time and uncertainty when they affect a choice. Mission Control can show both world truth and a character’s belief.

A reservation belongs to Argosy. A pilot learns about it when the grant arrives. Receipt of a transmission, the right to occupy a berth and physical contact are separate facts. A listener may hear a grant without being entitled to use it. Preserve a reservation through a lost reply and retry the same request before making a second commitment. These are design constraints for future radio and radar. Today the watch assigns the reservation directly and the radio log narrates events.

Loom decides to seek fuel, chooses or accepts a berth and records consequences. Unreal owns flight, local safety and physical evidence. The live adapter checks pose and timing before admitting a report. An actor may need to know that an approach is infeasible or an order expired. Only pass maneuver details back when they affect a decision, accounting or verification. Revisit this boundary when a new behavior needs a new observable fact.

[Engineering checks](quality.md) · [Physical recovery](../test/quay_recovery_test.exs) · [Current grant checks](../lib/loom/flight.ex)

### Applying 013 to a future radio

Suppose the Skiff requests fuel and Argosy reserves H02. Interference erases the reply for the Skiff while someone else hears it. Argosy still holds H02. The Skiff knows only that it asked. A listener may infer that a ship is approaching but cannot use its berth. Mission Control should be able to explain each perspective. A radar echo supplies a position estimate at a particular time. It gives no information about the target’s commitments.

This case is a useful acceptance test for a future communications change. The existing watch has no propagation or interception model. For background, see Tarn Adams’s [March 4 development note on rumors](https://www.bay12games.com/dwarves/dev_2014.html) and [simulation principles](https://www.gameaipro.com/GameAIPro2/GameAIPro2_Chapter41_Simulation_Principles_from_Dwarf_Fortress.pdf).

### 014 · Speech occupies the transmitter

**Accepted 2026-12-31.** A broadcast starts, occupies a transmitter and finishes. Receipt at the last word can trigger a decision. Each speaker has a FIFO queue. Simultaneous speakers remain intelligible for now. The local service set has separate pilot and tower carriers. A listener can hear another pilot’s instructions but cannot act on that pilot’s clearance.

The Skiff’s fuel request, Argosy’s reply and the readback run in simulation time. Argosy holds the berth while speaking. The Skiff cannot start approaching until readback completes. Save the queue and committed lane through restarts. [Service radio and timing](plans/6d-radio.md) · [Receiver](https://control.loom.voyage/radio)

This supersedes the direct allocation path for new live Skiff requests described in 013. Its lost-reply example remains deferred until unreliable communications serve a concrete purpose.

### 015 · Test what an actor can know and decide

**Accepted 2026-12-31.** When adding a behavior, test how an actor obtains information, when it can use that information and what decisions its commitments permit. Requiring a particular crisis, rescue or construction schedule would turn a possible history into a rule of the universe.

Run paired cases. Hold the actor’s observations, prior state, clock and random draws fixed while changing a hidden fact. The choice must stay the same. Then deliver relevant evidence and check the rule again. Other actors and the physical world may still respond differently to the same choice.

Use exact timing checks for specified mechanics such as [transmitter occupancy](plans/6d-radio.md). Use longer runs to find surprises and check invariants such as exclusive custody. Promote an observed sequence to a required outcome only when we can name the rule that guarantees it. [Review checklist](quality.md) · [First Ashgrove proposal](plans/7a-ashgrove.md)

### 016 · Ashgrove grows from installed parts

**Accepted 2026-12-31.** Use the new Ring Eight kit as the sole source for the construction front. Derive geometry, mating surfaces, contacts, collision and distant views from the new components. A previous whole-station model could display completed work before a crew installed it. Exclude it from the live scene, including hidden geometry, placement references and fallbacks. Leave archived work untouched.

Loom keeps a durable record of what occupies each position. Unreal can change rendering detail without changing that record. Old Town has a separate modeling effort. Connect it through named freight interfaces when ready. Extend the kit when the next physical operation exposes a missing interface. [First commission](plans/7a-ashgrove.md) · [Measured truss](plans/7a-b1.json)

### 017 · Construction belongs to the outer ring

The seven inner rings are closed. The workfront has a single persistent identity, separate from the flying truss. Individual bay operations have stable addresses within that front. A fixture can serve only one job at a time. The foreman can give another bay a different tool while it waits. A local electrical check does not activate the collector. Districts stay dark until the entire ring closes.

The original fixture study used measured tool strokes. Its scheduling tests remain an offline capacity exercise. The live freight watch now advances through specific commissions under decision 018.

### 018 · Each product has a home in Old Town

Each Ring Eight product family has its own factory identity, dispatch gate and queue. The [sixteen-site register](plans/old-town-factories.csv) is the contract with the city team. A left and right bridge can share a works. A cowl frame and its different trays can share a works. A welder, scanner and pin stroke are actions. A factory makes the tool or the part. A work order at the ring decides when to use it.

A payload retains its identity from the rack to its permanent seat. Free DT-01s use FlightWeave and trim. The attached load uses JetSelect with the main engines of the drones on its own sockets. The receiver takes the weight before withdrawal, then closes and locks after clearance. Only the active grant, matching order, released crew, completed mechanism and in-tolerance pose can give Loom a receipt. Time spent in flight alone cannot install cargo. An unimplemented route stays pending. See [Old Town](plans/7a-old-town.md).

### 019 · One live universe

**Accepted 2026-12-31.** The live watch grows in place so flight authority, persistence, load and proximity problems appear as each feature lands. Keep the existing ActorSync world ID `argosy` for continuity. The first shared load imports all three Ring Eight records together and preserves the foreman journal. The Ring Eight datum is 25 km down the negative Y axis, a provisional placement. Only the boundary translates coordinates. The foreman still measures each fit in metres relative to the local datum.

Use the same session to cross between sites. Changing cameras never releases a physics grant or commissions another part. Isolated fit tests and films remain available offline. Revisit the single host when measured capacity calls for multiple regions. [Import and recovery tests](../test/universe_host_test.exs) · [Flight host](../lib/loom/universe_host.ex)

### 020 · Independent arrivals with a single stern

**Accepted 2026-12-31.** A busy refinery should still see further vessels approach. Every 30 seconds the pool makes a fresh draw with about a 0.38% chance of arrival, based on 20,000 expeditions averaging five years. The operator button asks for the same kind of arrival without the probability check. There is no countdown, missed-draw backlog or preordained next visit. The first legacy return keeps its existing flight.

Each arrival carries its own visit, catch, fuel, heading and measured motion. Loom samples the half of the sky away from Jupiter, screens for the outbound corridor, the collimator and nearby arrivals, and assigns one of four holding gates. At capacity, distant traffic stays in the pool. The leading visit must settle at its gate under physics authority and wait for the previous visit to leave the local service cycle. The stern grant changes the directive of the existing body. Reseeding the position or granting fuel for a manual arrival would violate custody.

**Gate count superseded by 021.** Four gates and one complete service cycle at a time are initial limits. Revisit them when we can overlap stern, gallery and beam service safely. [Arrival tests](../test/inbound_test.exs) · [Admission](../lib/loom/return.ex)

### 021 · Holding positions expand with inbound traffic

**Accepted 2026-12-31.** Supersedes the four-gate limit in 020. A full set of nearby holds says nothing about the number of ships returning from the field. Loom can assign further positions in rows spaced 1,240 m apart, starting 6,600 m aft. Each position is 620 m off the approach axis. Preserve the original four coordinates and the assigned route in each ship's saved directive. A free position can be skipped if another inbound path crosses it. Never renumber ships as the queue moves.

The [planner](../lib/loom/inbound.ex) checks planned segments with at least 280 m of centreline separation, including the lateral merge into the stern lane. Beyond 55.6 km from the assigned gate, reserve an additional 2.5 km on each side for each ship's unfolding sail. It may decline an arrival if its bounded search finds no clear route. Unreal steers the hull to its own hold and, after admission, turns in at that row before approaching the stern. Only the oldest settled visit at the head of the queue can take the next service cycle. ActorSync grants and rendering still have finite capacity. Revisit those budgets with measured traffic before expanding active physics. [Separation, fifth arrival and saved queue tests](../test/inbound_test.exs)

### 022 · The workfront advances from receipts

**Accepted 2026-12-31.** After the first truss and dipole, the [production foreman](../lib/loom/ring_production.ex) continues with the existing survey. Identify deliveries by absolute pitch and operation. Commission only the next required job at a pitch. A crew retains its dispatch cell through the return leg, while another crew may take the next job after release. Four cowl outlets share one armour shop. Welding, inspection and retaining work happen at the rim.

The workfront grant covers the carriers and local equipment together. Loom owns assignments, leases and the durable acceptance book. Unreal owns travel and contact. It reports lane, pitch, operation, phase, distance, velocity and expenditure. Require the matching grant and issued order, completed release, error at most 1.5 mm and speed at most 1 mm/s for a receipt. Loss of authority freezes movement. Reconsider separate carrier grants for individual fuel inventory or interacting traffic.

As the oldest bay closes, shift the 25-bay window. Preserve both existing arcs, skip the intervening finished span and stop when both gaps close. Only Ring Eight receives work. [Verification](../test/ring_production_test.exs) · [Limits](plans/7a-ashgrove.md)

### 023 · Live dispatch uses Loom.Radio

**Accepted 2027-01-01 · first crew integrated.** The construction and service networks share [Loom.Radio](../lib/loom/radio.ex). Every transmitter queues its own sentences. A tuned station can listen. Only a completed message to the right actor can authorize the next action. The [truss controller](../lib/loom/truss_dispatch.ex) owns commissions and reservations. Unreal owns movement, meters and physical clearance. ActorSync carries orders and evidence. Expand to additional crews after proving the [first crossing](plans/7a-ashgrove.md#live-dispatch-through-7a).

The provisional local distance limit is superseded by 024.

### 024 · Reliable reception throughout Loom

**Accepted 2027-01-01.** Registered stations on a network have reliable links throughout Loom. Distance alone cannot prevent the foreman, a work crew or a service pilot from making contact. The approach holding point remains a navigation procedure. A queue can still form when a controller has several replies to send. No loss, interference, relays or signal fade. Reconsider for travel between settlements. [Radio tests](../test/radio_test.exs) · [Dispatch tests](../test/truss_dispatch_test.exs)

### 025 · One crossing for parallel truss deliveries

**Accepted 2027-01-01.** Two crews can load, fly and return independently. A receiving truss needs a preceding joint. The [traffic controller](../lib/loom/truss_traffic.ex) gives the earlier pitch priority, even if the later crew calls first. It issues one serial-specific clearance at a time over 407.125 MHz. Its reservation survives disconnection until the owner reports physical clearance. A following crew can enter the bore while the first is still outbound. The receiver requires a receipt at the preceding pitch before final approach.

The pump ledger names one visiting drone and its home bed. Reconcile the physical return with the accepted duty before allowing that crew to depart again. [Queue and restart tests](../test/truss_traffic_test.exs) · [Live flight evidence](plans/7a-ashgrove.md#two-crews-at-7a). Revisit priority for loads without structural dependencies. Check the other four bed routes before opening them.

### 026 · Home meters and service clearance are separate

**Accepted 2027-01-01.** The six surveyed beds have 48 distinct DT-01s. An eight-member crew can finish a duty while another bed has a member at Argosy. Each reading belongs to its own pitch and seat. Only one free drone at a time owns the H02 route. A conflicting low crew keeps its home stop until that route becomes available. Replayed readings do not spend fuel twice.

Reserve enough for the next route as well as the 40 kg service reserve. Bed 14 needs a higher allowance because of its rail detour. Validate a change in service speed by checking the next accepted load after the return, including pump restarts. A successful docking alone can leave a pilot short of dispatch fuel. Revisit these allowances with new bed locations, vehicles or measured burns. [Six-bed record](plans/7a-ashgrove.md#six-crews-at-7a) · [Tests](../test/truss_traffic_test.exs)

### 027 · The carrier and the magnet have separate commitments

**Accepted 2027-01-01.** A saddle opens one order at the magnet works. The foreman, works and carrier use the same timed radio as the truss crews. Release the flight after readback. A seated magnet can receive its pins while the carrier is still flying home. Neither receipt implies the other. Keep the serial with the absolute Ring Eight bay after the front advances. Reconsider the one-winding-per-bay identity when we introduce replacement parts or rejected loads. [Trial and remaining work](plans/7c-magnet-works.md) · [Tests](../test/magnet_works_test.exs)

### 028 · Argosy owns the DT-01 tanker

**Accepted 2027-01-01.** Old Town knows which carriers are home and which pilots need fuel. Argosy owns the tanker, decides whether to send it and accounts for the fuel it loads. Where the ship waits between calls does not change ownership. A future tanker pilot handles its own flight and Unreal confirms physical contact. Keep propulsion fuel, deliverable cargo and station stock separate. A quote moves no fuel and cannot override an existing H02 grant. Revisit dispatch ownership if an independent operator takes over supply. [Capacity study](plans/7c-tender.md) · [Quote and dispatch tests](../test/tender_test.exs)

### 029 · Each DT-01 chooses its own fuel stop

**Accepted direction 2027-01-01.** This refines 028. Old Town can report demand. The drone asks by radio and chooses whether to fly to a parked tanker, seek direct Argosy service or wait. Argosy owns both tankers and the inventory. Each tanker pilot parks near likely customers, honours accepted rendezvous and goes back to an assigned Argosy bay to replenish an empty delivery tank. The tanker retains separate propulsion fuel.

**Proposed first decision rule.** Compare when the drone can be back at its own mount ready for the next duty, using its own fuel readings, route estimates and recent replies. Test the reasoning under different observations. The pilot has no privileged view of remote queues. [Choice and service protocol](plans/7c-tender.md#choosing-a-fuel-stop). Live service still uses H02.

## Maintaining this record

When we agree on a consequential boundary, add the next numbered entry here in the same change as the plan or implementation. Include the date, status, reason, practical consequence, evidence and what would make us reconsider. Update the table above. Keep a proposal in its plan until agreed. To change an accepted decision, link its replacement and mark the older entry superseded so the history remains readable.

## 6B · Ice belongs to Argosy after intake

**Accepted 2026-12-30.** The watch owns the process queue, recovery, intermediate storage and numbered deposits into TK-01. The flight receipt supplies identity, mass, composition and acceptance time. Neither a departing Dredger nor a renderer outage pauses the plant. Only deposited fuel can back a berth reservation. The manual refill control remains a separate test input. [Line rules and recovery](plans/6b-refinery.md) · [Mission Control](https://control.loom.voyage/refinery)

## Connected reserve and slow quay maneuvers

**Accepted 2026-12-30.** Argosy operates 24 independent processing lines and one pooled gauge for the ten attached spheres. The nine additional spheres bring a one-time 540 tonne opening inventory. Loom persists the assignments, output and stock. Unreal keeps responsibility for every gram demanded by the nozzles. The new Skiff pilot spends less delta-v by slowing turns and coasting between racks. [Calibration, migration and stress cases](plans/6b-refinery.md#opening-inventory-and-demand)

## Ring Eight crew relief

**First truss crew, 1 January 2027.** The carrier pilot owns the locked flight. Each DT-01 can seek fuel once the frame is safely home. Argosy controls approach through radio clearance. Only physical connection can initiate transfer. A return requires the same physical mount. Other lanes can keep working while a crew waits. [Division of authority and evidence](plans/7b-drone-relief.md#commissioned-crew).

## Watch names the next thing worth seeing

**Proposed 2027-01-02.** The Director keeps Unreal on one screen and [Watch](../lib/loom/lookout.ex) on the other. It lists moments with a known deadline or a measured distance, and orders them by an estimate it never shows. The keys are those of the unified Unreal window. The watch now records when the last physics grant ended, because ActorSync moves the time on a held pose forward whenever it is read. A watch that has seen no flight leaves that time unknown. [Pace](../lib/loom/pace.ex) compares a leg with recent ones like it, counts only time in flight and forgets on restart. No rule may read either. [Tests](../test/lookout_test.exs).

### 030 · The first operating fuel exchange

**Accepted 2027-01-02.** Argosy operates Keel, Fork and the direct H02 service. A free pilot asks each provider on a separate service net using the existing radio scheduler. The pilot can reason about heard offers, its own fuel and duty, and an estimated return. A provider owns its stock and rechecks the grant. Unreal owns the measured burn, coupling, elapsed contact and clearance. Loom owns the ticket and the atomic transfer. One free-flight corridor limits simultaneous departures from the works. It does not require a process per vehicle. [Evidence and current limits](plans/7c-tender.md#first-operating-watch)

### 031 · Reload from a measured connection

**Accepted 2027-01-02.** Argosy owns a single H01 reservation through readback, contact and physical clearance. Each tanker retains its identity and lifetime burn across cycles. Unreal reports contact time, motion and burn. Loom credits the flight reserve before the cargo hold and debits the same mass from Argosy in that checkpoint. [Rehearsals and limits](plans/7c-tender.md#loading-at-h01).

### 032 · Trace the participants in a decision

**Accepted 2027-01-02.** Use stable actor IDs for messages, decisions and physical handoffs. The host writes a bounded, private journal after successful checkpoints. Only the checkpoint is authoritative for restart. Trace both participants, the ticket or cycle, and quantities in explicit units where applicable. The journal omits raw packets, credentials and message bodies. [Reading a trace](../RUNNING.md#actor-journal).
