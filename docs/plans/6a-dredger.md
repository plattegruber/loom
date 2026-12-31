# 6A · One return out of thousands

[Decision log](../decisions.md) · [Ice asset brief](ice.md) · [Dredger](https://loom.voyage/wiki/dredger/) · [Argosy](https://loom.voyage/wiki/argosy/)

**The opening shot.** Stay near Loom. The first thing to resolve against the stars is a white crescent, then the paired braking jets beside it, then a battered orange tug. On departure let the hull disappear before a ripple of sunlight crosses five kilometres of silver. Keep both shots possible without a special flight script.

## Counting ships

Argosy, eight Skiffs and Dredger 07 are ten vessels in this encounter. The Step 5 display of 8/8 counts Skiff physics grants. Argosy already has durable station state in Loom and a local Unreal vessel and pilot. It is absent from the Skiff-only ActorSync registry. Give the fixed station a stable identity and station binding without requesting a mobile physics grant. Separate vessel count, active physics grants, detached cargo and estimated expeditions in Mission Control. Use distinct keys for Skiff 07 and Dredger 07.

## 6A.1 · The distant fleet

**First deliverable.** One aggregate fleet, one nearby encounter, one stern reservation. Block the intake while a loaded 07 comes in. Watch the pilot brake to a safe hold under JetSelect. Restart Unreal under braking. Confirm identity, catch, fuel, position and velocity. Do this before a first release.

- A fleet service in Loom owns counts by expedition stage, a seeded arrival schedule and the next sequence number. Advance cohorts by time and departures. No tick, actor or orbital integration per absent hull. Use a compact exception record for a named returning veteran, an outstanding beam booking or an unresolved commitment.
- Generate a unique visit from fleet seed and sequence. Atomically persist its identifier, hull, arrival fuel drawn once between 10% and 20% of its own capacity, condition, catch or empty outcome and entry trajectory. Sample once per visit. Loading a snapshot, losing a grant or swapping cameras cannot reroll any field. Preserve the hull’s efficiency calibration across named visits.
- Promote in a station-relative approach region far enough out to cover detection, preload and a conservative loaded stopping distance. Loom starts the local actor. ActorSync binds the pilot and body when safe. If Unreal is absent keep the reservation and pending entry. A distant glint or surveillance return can precede a full rig. Rendering detail is camera dependent. Existence is independent of any viewer.
- On departure use a farther exit threshold and an outward dwell to prevent repeated crossing. Before retiring, require closed custody, clear lanes, settled meters, checkpoint and acknowledgement of the handoff back to the expedition schedule. Preserve any continuing beam interval in that schedule. Release the grant, binding and local actor idempotently. Never retire an occupied, inbound or disputed ship.
- Scale test with 20,000 away and about four local as an example, not a cap. Verify bounded process count and no distant per-ship updates. Force two arrivals, missed acknowledgements, clock catch-up, a camera teleport and an exit-boundary reversal. Keep the eight couriers working. Compare entry state across restarts. Avoid generating a burst of ships inside the quay after downtime.

## Traffic experiment · 30 December 2026

Run `elixir docs/plans/approach.exs` for the dwell comparison, or append `--sweep` for 32 seeds. This offline model samples the total arrival rate from the number away. A fixed time near Loom stands in for actual lane, braking, service and departure decisions. Each local record gets an independent fuel draw and a catch variant. Every trial checks population conservation, the fuel range and agreement between a checkpoint restart on day 171 and a continuous year. Production snapshots will need a versioned schema.

With 20,000 expeditions, independent exponential return times averaging five years, and nine hours locally per visit, the trials averaged 10.98 arrivals per day and 4.12 present. More than four were present about 39% of the time. The largest peak was 16. Use 16 as a congestion rehearsal. With that arrival rate, a single intake serving every arrival must average under 2 h 11 min per visit to keep up. Three days of processing per loaded return would imply about 33 simultaneous lots. These are illustrative assumptions. Successful catches, demand and refinery capacity must be balanced together.

### First return in Mission Control

[Watch Dredger 07](https://control.loom.voyage/returns) · [Admission and evidence](../../lib/loom/return.ex) · [Host tests](../../test/return_test.exs)

One encounter is active at a time. The initial condition is a boundary crossing 61.2 km out at 60 m/s. The pool accounts for 19,999 away and one local. The pool schedules the next arrival after the local flight returns authority. The first live catch was admitted before the 6A.2 upgrade and retains the measured Split Keel asset (146,631.491 kg). The visit draws 10–20% of a provisional 50 t fuel tank once. The provisional bare tug weighs 50 t. Velocity, attitude, engine meter and visit survive a renderer restart.

The pilot aims for the loaded centre at (−91, 1050, 55) m in the Argosy frame, 783.33 m outside the intake. The stern stays closed and reserved. The six worker bays are independent. The pilot needs a settled approach for two seconds. Loom validates the visit, authority, freshness, pose and velocity before accepting the stop. In 6A.1 the pilot stopped there. In 6A.2 it waits for permission to proceed from this same checkpoint.

In the isolated late-approach rehearsal, the renderer failed during braking with 20.383 m left to fly. The next grant restored 1.248 m/s and 8.629 kg cumulative burn at exactly the checkpointed position. All nine mobile bodies resumed. The tug settled 8.5 mm from its target. This test starts 27 m outside the hold and its burn is not the cost of the full approach.

### The first visible glint

In the [Dredger 07 art rehearsal](https://loom.voyage/asset-diary/dredger/returner/) a 5 km sail caught sunlight at 61.2 km when the 20 m hull could no longer be distinguished. This is a tested view, not a maximum detection distance. A long lens can see farther. Existing background hulls omit the foil. Give distant arrivals and departing tracks a low-cost pair of reflective wings using the same sun, planet, pose and deployment fraction. Avoid allocating the detailed 540,709-triangle hull and 327,680-triangle catch until they matter. Compare the glint and silhouette across both transitions on an uncut approach, an outbound reversal and a spectator camera change. Test renderer cost separately from actor count.

## 6A.2 · The last correction

A seeded draw selects a [new irregular catch](ice.md) within measured grip, plume, visibility and intake limits. Vary silhouette, mass, composition and size. Preserve the generated load throughout its life. Measure volume and mass distribution on the closed proxy. The ten-metre clearance gauge is an upper bound. A uniform scale of the old rock cannot guarantee that the shoes meet both shoulders.

Reserve the **dedicated Dredger intake at Argosy’s stern** independently of the six service hangars. Require a clear swept volume for the fragment and a feasible braking and escape path for the empty tug. If either fails, keep the fingers shut and hold. Stage both small and large catches, including one at the low end of arrival fuel. The dry-flight concession remains in force.

The old FleetFuel.cpp replay suggests a 48.33 m coast to the lip at 3 m/s and a twelve-second stop for the tug. Use those figures as comparison shots. Check actual centre, offset, rotation, thrust limits and clearance in station coordinates. The fragment and tug share the same local velocity at the instant of release, including rotation at the grip. Remove the load from the tug’s mass and inertia when the shoes withdraw. The free catch coasts. Only the tug brakes.

Commit one raw-ice receipt after the entire catch clears the intake. Do not free the reserved approach until the tug is clear. Interrupt before release, in free flight and after acceptance with a lost reply. Recover one catch or receipt, never both, and never mint fuel on delivery.

### Installed approach and custody rules

[Mission Control](https://control.loom.voyage/returns) · [Pilot reports](../../lib/loom/return.ex) · [Station register](../../lib/loom/watch.ex) · [Receipt and rejection tests](../../test/return_test.exs)

On a new admission, the visit, entry time and fuel draw seed a choice of revision E meshes. The durable instruction carries the choice through an upgrade. Dimensions, mass and centre use the authored proxy for each variant. The recoverable fractions are provisional balance inputs. No refinery runs in this step.

| Catch | Mass in kg | Assumed recoverable fraction |
| --- | ---: | ---: |
| Split Keel | 146,631.491 | 60% |
| Old Crust | 115,288.741 | 43% |
| Blue Shelf | 87,579.481 | 73% |

In the S01 frame the intake axis runs toward decreasing Y at X = −91 m, Z = 55 m. The lip is at Y = 266.67 m. The static station test uses actual LOD0 triangles against three conservative boxes covering the ice, loaded approach and empty departure. It is a clearance check for this assembly, not general traffic avoidance. Invalid geometry keeps the tug at the first hold. An unconfirmed approach targets a second stop at Y = 366 m.

| Transition | Physical evidence | Lasting result |
| --- | --- | --- |
| Holding → inbound | Settled at the first hold with the corridor checked | Assign the reserved centreline to this visit |
| Inbound → cleared | Within lateral, attitude and velocity limits between Y = 390 and 475 m | Authorize the gripper sequence at 1.65 m/s |
| Cleared → drifting | Independent fragment motion and a braking tug after the Y = 328 m release | Remove the load from the tug, keep the intake reserved |
| Drifting → accepted | Stopped tug and a complete fragment about 60 m inside the throat | Materialize one raw lot keyed by catch ID |
| Accepted → clear | Tug settled at (−1, 340, 55) m | Free the stern reservation |

One ActorSync v2 checkpoint contains the tug motion, cumulative engine meter and either the gripped marker or the independent fragment pose and velocities. Ice is passive cargo under the same grant. On a release frame Unreal gives each centre its own inherited point velocity, rebases the tug without moving its mesh, and flies the empty hull using JetSelect. The free fragment has its own undamped Chaos sphere and no thrust. The tug uses a box proxy and a fuel tank centred at the bare hull balance point. These approximate rotational response. The actor never runs an elapsed-time catch-up during an outage.

The accepted instruction contains the original acceptance timestamp. The Argosy register projects that receipt into raw inventory idempotently, including when the host dies between the two writes. A stale, unowned, misaligned, partial or duplicate report cannot book another lot. Historical checkpoint coordinates retained after acceptance are evidence only. There is no second active fragment and no increase in fuel stock.

## 6A.3 · A customer in the queue

The empty tug requests service through Argosy’s existing register while the plant works. Check the S03 carriage at live H03 first. Keep a Skiff already occupying the lane. Verify the folded envelope, cap, wrist and door sweep before enabling more berths. Pump against existing stock only. A slow refinery cannot evict the tug or free a lane by timeout. Close the coupling, retract the arm, clear the lane, then route out to the sail corridor. Repeat with the berth free, occupied and short of stock.

**Propulsion per hull.** Give each vessel measured dry mass, propellant capacity, current fuel and calibrated mass flow per engine family. Meter achieved thrust over time using its effective exhaust velocity. Mass includes cargo only while held. Keep measured local burn separate from estimated fuel consumed before entry. Do not silently apply the Skiff’s exhaust velocity or a single mileage multiplier to every tug.

### First service order

The pilot requests service from a settled hold after the intake is free. Each visit requests **12,000 kg** from existing stock. This provisional beam-assisted sortie allowance leaves room for postal traffic. The heavy connection passes **40 kg/s** for five minutes. Skiff lines stay at 2 kg/s. Refining is independent. The catch remains raw.

| Owner | Responsibility |
| --- | --- |
| Loom watch and Argosy register | Keep the service order, queue time, H03 ownership, pump timestamp and remaining grams together in the station snapshot. Count the balance in promised stock. Allow compatible traffic on other lanes while H03 is occupied. |
| Loom flight host | Publish the cumulative transfer alongside the visit and retained ice receipt. Accept reports only from a current grant with a recent settled pose and the expected step. Replay cannot add fuel. |
| Unreal pilot | Use JetSelect for translation and rotation. Follow the outer lane, align with the open port and prove the B1 wrist seated. Reprove motion after losing authority. |
| Unreal presentation | Animate the hatch, carriage and arm. Amber denotes an inactive line, green indicates pumping. **R** follows Dredger 07. |

The route uses metres in the S01 frame. At (−1, 340, 55) the tug has freed the intake. Turn to yaw 90° and move to (75, 340, 55). Follow the gallery to Y = −415.9795, descend to Z = 0, and approach X = 2.4. This places the hull datum at X = 0. Seat only with the door open, cap open and tip error below 8 mm. The authority checks the corresponding body pose within 10 mm. Reverse the arm motion before backing away. Keep H03 until the tug has risen above the apron. Stop again at (75, 340, 55) with the sail folded.

An outage stops motion. A sealed line can keep pumping under station authority. If the valve closes offline the tug still owes the full withdrawal and clearance sequence. A shortage before assignment never creates inventory. If a shortage occurs while pumping, preserve the connection. The decision to sail and the beam remain separate.

## 6A.4 · The beam and the next return

Loom schedules a projector bank, line of sight and energy budget. The individual pilot clears the deployment sweep, turns broadside and confirms an open, aligned sail. Show real blanking and retargeting of the assigned optics. Apply light pressure as an external force in Unreal. For an ideal normal mirror the upper bound is twice intercepted power divided by light speed. Model incidence, intercepted fraction, pointing, reflectivity and exposure limits before choosing production values. The beam can accelerate an outbound tug or brake an inbound one. It cannot pull a receding ship back.

JetSelect allocates any commanded jets, including trim. The beam consumes station energy and projector time. Coasting and beam impulse alone incur zero onboard propellant. Compare an identical voyage with a full window, delayed window and no beam. Log onboard kilograms, beam energy, beam impulse, elapsed time, received ice and yield separately. Compare hull efficiency at matched load and maneuver. Keep empty returns visible.

After exit, advance the expedition statistically. A far beam booking can reserve time and energy without a distant physics body. Run a second visit through a shortened test clock for distant time only. Verify the first visit remains closed. Return frequency should emerge from cohort size and trip durations.

### Operating the outbound lane

[Departure policy](../../lib/loom/beam.ex) · [Gate tests](../../test/beam_test.exs) · [Live watch](https://control.loom.voyage/returns)

| Owner | Decision or evidence |
| --- | --- |
| Argosy in Loom | After the ice receipt, free stern, completed H03 transfer and a settled hold, reserve Equator for one visit. Enforce a 300 s window and 900,000 GJ ceiling. Record delivered energy once on close. |
| Unreal pilot | Cross to (335, 340, 135) folded. Use JetSelect to reach −26 m/s along Y. Beyond Y = −4100 m turn about X and take 160 s to deploy. Confirm span, attitude and projector alignment. |
| Argosy optics and Chaos | Aim installed heads at two sail patches. Apply external force through the centre of mass while the bank is locked. A lost lock blanks the bank and spends window time. A disconnected simulation freezes exposure. |
| ActorSync | Keep the reel, window clock, GJ, N·s and current power alongside pose, velocity and the engine meter. Recover them together. The host must regain the physics grant before retiring the entity. |
| Expedition pool | Require eight seconds of fresh outward checkpoints beyond Y = −64 km. Close the visit, retain the raw lot and last flight receipt, release its local row, and schedule the next encounter. Each new visit gets a fresh ActorSync ID, group and catch. |

The first calibration uses 3 TW aggregate optical power, one-second ramps, 96% interception before pointing and incidence losses, and 99.995% reflectivity. The two patches share a single resultant along the sail normal. These are experimental settings. The model omits heating, beam divergence, flexible-body torque and generator replenishment. The energy account meters optical output. The working lane is reserved by geometry. The pool samples an exponential gap using 20,000 expeditions with a five-year mean voyage, after clearance. This serializes the local traffic and understates arrivals when the lane is occupied. It does not integrate individual distant ships.

The short-window control starts a 65,645 kg tug at 26 m/s with 15,645 kg aboard. Across 20 s, full light produces 31.435 m/s, delaying ten seconds gives 28.576 m/s, and a dark bank leaves 26.000 m/s. All three keep the same engine meter during exposure. The test begins after the tug has paid for the outbound burn. Only the separate boundary rehearsal advances the distant clock.

## What passes to [6B](6b-refinery.md)

A raw lot records catch ID, measured mass, recoverable fraction, plant efficiency, acceptance time and processing state. Argosy takes several simulation days to process it, independently of its Dredger. Limit the plant by throughput and concurrent capacity. A queue may delay the next lot. Persist start and finish, residual material, recoverable mass and remaining output. Never credit before completion. Make settlement retry-safe through a restart, including an outage that spans completion.

For a proposed balance test only, 100 t at 60% recoverable content and 75% recovery gives 45 t after three days. At Step 5’s initial 48 t in a 60 t tank, only 12 t fits. Keep the other 33 t pending. Conserve input mass across product and residue. The existing batch API rejects overfill, so transfer in uniquely identified portions as capacity becomes available. Throughput, voyage cadence, optical power and hull calibrations remain tuning decisions.
