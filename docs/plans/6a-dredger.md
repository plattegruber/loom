# 6A · Bring one Dredger home

**Proposed 2026-12-30** · [Decisions](../decisions.md) · [Roadmap](https://loom.voyage/roadmap/) · [Dredger](https://loom.voyage/wiki/dredger/) · [Argosy](https://loom.voyage/wiki/argosy/)

Dredger 07 has been away for years. Its first radio call reaches Argosy while a mail Skiff occupies the only berth we have checked for the tug. Can 07 deliver its catch, wait its turn for fuel and depart for another voyage without a cut in the simulation?

The viewer stays near Loom. The first shot is a speck resolving into a tug with a load. The last is a glint of sail beyond the traffic lanes. The most important shot holds both the braking tug and the coasting ice in frame.

## Existing work to keep

The Argosy 66 replay in Perijove’s `FleetFuel.cpp` drives the tug and ice from one clock. `Dredger.cpp` and `Argosy66.cpp` supply the rig, cargo, cap and service arm. Keep the replay as a visual reference. In the live watch, drive these movements from confirmed events and measured poses. Reuse the art before commissioning new geometry.

The connected watch currently assumes eight Skiffs in places including the motion meter, map and pilot. Introduce a distinct Dredger type. Exercise mixed-type snapshots before allowing the ninth vessel onto the production watch. Dredger 07 and Skiff 07 must remain independently selectable.

## Four playable milestones

### 6A.1 · The inbound call

Give one persistent Dredger a voyage and one catch with stable identities. Start the first rehearsal at the edge of local traffic with a loaded return. Let Loom grant the approach or send the tug to a named holding point. Show the reason, current owner, next stop and predicted arrival in Mission Control. Fly the last approach through the Dredger pilot and JetSelect with the mass of both tug and ice.

**First review.** Watch 07 brake to a hold with the grapple closed. Restart Unreal under braking. Confirm the same load, pose, velocity, meter and intake claim. Deny an unsafe inbound trajectory and show why the pilot is waiting. All eight Skiffs continue to use the quay.

### 6A.2 · Let go

Reserve the intake separately from the six fuel bays. Require a clear bore, enough clearance for the entire moving catch, an achievable braking and escape path for the empty tug, and a fresh grant. Keep the jaws closed if the checks fail.

The replay gives us a useful first comparison. Its release and lip references are 985.00 m and 936.67 m along the station axis. At 3 m/s the centre crosses after about 16.1 seconds. The tug stops in roughly 12 seconds over 18 m. Verify the mesh origin, actual grip offset, bore radius and braking authority before treating those numbers as flight limits. Do not copy the replay’s timer into the pilot.

Transfer the same catch from attached to free flight when the shoes clear. Inherit the release pose and velocity, including any motion at the grip from rotation. Apply the lower mass and inertia to the tug. With no applied force the catch coasts. Require its trailing surface to clear the intake plane inside the safe opening before Argosy records one raw-ice receipt. Keep the intake reserved until the tug and cargo are clear.

**Review.** Interrupt before release, in the gap and after acceptance with a lost reply. Recover the same catch exactly once. No second rock, invisible tug on the ice or direct increase in usable fuel. Watch the same approach wide and from the lip.

### 6A.3 · A customer at its own refinery

After delivery, request fuel through Argosy’s existing register. Initially restrict this hull to S03, displayed as H03 in the live watch, pending a fit check in the shared station frame. Measure the folded tug, port and carriage travel. Keep the authored stop. The arm travels to the cap. A Skiff already in the lane keeps it. Use the same holding and clearance rules as the Skiffs and keep unrelated compatible lanes working.

Validate the door, hatch, wrist and connection before pumping. Consume existing stock at the configured rate. Test the loaded-to-empty mass change, fuel meter and bay release separately. The pilot retracts the cap after the coupling withdraws and departs under thrust. Deploy the sail only when the entire opening sweep is clear. Turn its broad face toward the beam. Keep the tug visible until it crosses the outbound boundary.

**Review.** Run with H03 free and occupied. The resulting flights must differ without changing a schedule. Show who is blocking 07 and why. Repeat during transfer and before lane clearance.

### 6A.4 · A second voyage

Loom records the outbound crossing, voyage and future return opportunity. For distant operations, use a coarse persistent expedition with a finite target, time and outcome. A catch can come home empty. A loaded return consumes a distinct target once. The far voyage does not need rendered physics. A pending return waits for Unreal to accept a safe entry state. No ship appears inside the intake during downtime.

**Review.** Exercise a second return using a shortened test clock for distant travel only. Restart both processes separately. Repeat with an empty return and a busy intake. No duplicate grants, voyage, receipt or fuel credit. Let the public watch run on its own clock.

## State and handoff

| Record | Minimum lasting facts |
| --- | --- |
| Dredger | Hull ID, current voyage, directive, dry mass, propellant, cumulative burn, catch ID if held |
| Voyage | ID, hull, outbound crossing, target, return opportunity, outcome and phase |
| Catch | ID, source voyage, measured mass, shape envelope, current custody and last free-flight checkpoint |
| Intake | Reservation, assigned voyage, clearance state, reason for a hold |
| Ice receipt | Catch ID as unique key, accepted mass, station and acceptance time |

Loom commits custody changes once against the expected prior state. Unreal supplies the physical evidence while granted. Persist release and free motion together so recovery never has to guess which body holds the ice. If the evidence is incomplete, protect the approach and reconcile before resuming. Load older watches with the existing eight Skiffs and inventory intact. Seed 07 once through an explicit rollout action.

## Scope and open decisions

- **6A ends with raw ice.** Step 6B converts accepted mass into finite propellant batches. Step 6C adds other service customers. Step 6D tests the effect of a late catch. The first rehearsal needs enough pre-existing propellant for the return trip.
- **First engineering measurements** are the catch’s actual mass and envelope, the tug’s dry mass, fuel capacity, loaded and empty thrust margins and the S03 fit. The field guide’s eight-metre mass example and ten-metre visual catch describe different cases.
- **First balance decision** is how often Loom sees a return. Keep individual voyages long. Stagger ships already away when expanding the fleet. A compressed test clock can demonstrate the loop without making a single Dredger return every ninety minutes in the live universe.
- **Separate work** includes FlightWeave adoption for DT-01s, simulated laser propulsion over astronomical distances, physical extraction in deep space, and the wider economy.
