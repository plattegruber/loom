# Ashgrove · Continuous construction on Ring Eight

Open [Mission Control](https://control.loom.voyage/ashgrove) for orders and receipts. In the unified Unreal window press Tab from Argosy. Use **4** for the line, **5** for Old Town, **6** to follow active work, **7** for the receiver, **8** for the collimator and **9** for the carrier. The bracket keys select a crew for two minutes. Switching sites leaves the foreman running.

## Live dispatch through 7A

### Six crews at 7A

In the unified watch, **Ctrl+Shift+U** frames the full queue. **Ctrl+U** looks closer at the upper pair. Track the assigned pitch, crossing, pending clearances, H02 service and recent radio calls on [Mission Control](https://control.loom.voyage/ashgrove). The count covers crews on a duty, including those unloading or waiting for a member to come home.

| Bed | Lane | DT-01s | Factory and crew radios |
| ---: | ---: | --- | --- |
| 18 | 1 | 8111–8118 | 7101, 7102 |
| 16 | 22 | 8121–8128 | 7111, 7112 |
| 14 | 23 | 8131–8138 | 7121, 7122 |
| 17 | 24 | 8141–8148 | 7131, 7132 |
| 15 | 25 | 8151–8158 | 7141, 7142 |
| 13 | 26 | 8161–8168 | 7151, 7152 |

All use 407.125 MHz. The foreman is 7100 and 7A control is 7103. Each load has eight independent meters. The shared crossing stays reserved until the owner reports clearing the elbow. Return lanes run at different heights and lateral offsets. Bed 14 stops at X −3210 m, rises another 26 m over the transfer rail and continues to its holding point. Its empty carrier descends from 250 m above the bed along the last leg. Individual service flights use X −4200 m with a 180 m rise for bed 14. The local mesh sweep checked these routes against the factory and moving fixture envelopes, including the 48 service approaches. It does not cover arbitrary world traffic.

**Checkpoint contract.** Update Unreal before joining a six-bed watch. D,6 opts into the complete survey. A connected D,2 editor can finish the original pair before upgrading. Old single-crew work drains first. [YardPacket](../../lib/loom/yard_packet.ex) expands C rows for pilots and X rows for truss tickets, pickup cursors, physical markers and eight meters. Fixed-width radix 64 preserves micrometres and grams. The worst-case layout reserves 186 bytes of the 1,024 for the service record after 27 pilots and six X rows. A malformed compact row invalidates the observation.

**Local accelerated rehearsal.** Restarted after the first installation. The six crews installed trusses at pitches 36–41 with one receipt per truss and 0.723–0.762 mm final gaps. A second restart at H02 restored the active pilot and the other ongoing duties. Trial time compression does not apply in the unified watch. [Flight and queue tests](../../test/truss_traffic_test.exs).

### Two crews at 7A

**Earlier watch.** Bed 18 has DT-01s 8111–8118 and bed 16 has 8121–8128. Press **Ctrl+U** at Ashgrove to look across both holding positions. The [Mission Control workfront](https://control.loom.voyage/ashgrove) lists truss serials, destinations, stages, clearance holder and recent transmissions. Native flight runs at normal speed.

Both factories can lower and load together. They hold outside the shared ascent. The controller grants by pitch after hearing a complete request. A spoken readback precedes movement. Only measured clearance at least 125 m outbound or a subsequent leg releases 7A. The next flight can follow before installation. Final approach waits for the previous joint. Empty carriers bypass 7A on two lower routes and return to their own beds. The pickup calculations run on Unreal worker threads and use the existing solver and grip data. The bearing changes on departure and return are interpolated over the first kilometre of each axial leg.

The upgraded pilot advertises `D,2`. Finish inherited work and H02 visits before promoting a single-seat ledger. The T order carries lane, serial, pitch and movement permission. T evidence carries lane, serial, pitch, pickup tick and physical milestone. Lanes 1 and 22 have independent M meter rows. B rows encode the other seven-integer checkpoints in base 36 for the 1024-character field. The order and progress formats are paired. Use the current unified launcher once the workfront has upgraded. A host restart keeps both job records, the same speech queue and the existing installation archive.

**Accelerated local verification.** Both crews held at different elevations at the first restart. Truss 1 had clearance and truss 2 was waiting. Both pilots restored their own meters and pickup ticks. The two trusses installed once at pitches 36 and 37, with gaps 0.730 and 0.749 mm. Bed 18 dispatched truss 3 while bed 16 sent 8121 for fuel. A second restart recovered an interrupted Windows checkpoint during H02 service, including truss 3 at 92,694.231 m into its axial run. The member returned to bed 16 before the foreman assigned truss 4. This trial used a disposable watch, accelerated pilot steps and a low starting gauge on 8121. It verifies two crews on this pair of routes.

### First single-crew implementation

One B1 receiving truss at a time leaves upper-right bed 18 with DT-01s 8111 through 8118. The other five beds are outside this first commission. Existing in-flight jobs finish before their crew changes over. Other production crews retain their own work.

1. The foreman checks for eight available shoes, requests a serialled truss for the leading open pitch, and the factory calls the crew on 407.125 MHz. The crew answers before pickup. Mission Control shows the active truss, the reason for waiting, the 7A reservation and the most recent calls.
2. Unreal lowers the head, seats the shoes and brings the carrier to the load. It stops at contact until Loom accepts the evidence. The loaded crew flies to the holding point and requests 7A.
3. Traffic control reserves 7A for this serial on receipt of the request. Only completed clearance and readback authorize movement. The reservation survives a restart. The carrier crosses, climbs, enters the bay, then departs. Only an outbound pilot report at least 125 m past the elbow or on a later flight leg frees 7A.
4. At the receiver, the existing fit, speed and burn checks gate one installed identity. The attached crew returns on its own meter. A service visit holds the next commission until the drone is back in place.

The [foreman journal](../../lib/loom/truss_dispatch.ex) carries the load, pending speech, reservation and installed identities. The F2 order suffix `W,serial,pitch,permit` gates pickup, lift and crossing. The progress suffix `W,serial,pitch,tick,marker` preserves the fixed-step pickup cursor and reports contact, holding or clearance. A zero heartbeat advertises support. Existing M and R checkpoints retain the individual meters and Argosy service leg. Keep the trajectory and step rate stable for a saved load. The bearing change on departure is interpolated over the first kilometre. JetSelect solves translation. The first crew uses the [shared radio](../decisions.md#024--reliable-reception-throughout-loom).

### Integrated dispatch check · 2027-01-01

In an isolated accelerated run, the crew held truss 1 at the crossing on pickup tick 21,535. We stopped both processes during the readback. The restored pilot resumed with 32.393 kg already burned. The receiving joint registered a 0.730 mm gap and 0.896 mm/s terminal speed at pitch 36. All eight shoes came home. The low member, 8111, refuelled at Argosy H02 and returned to its seat. Only then did the foreman issue truss 2 for pitch 37. The crew began this test with 83 kg in 8111 and 110 kg in the other seven tanks. These are test inputs. Live inventory was untouched. Flight time was accelerated and the actual pump clock ran. This checks one bed, one carrier and the existing relief mechanism. It provides no measurement of six simultaneous departures or sustained frame rate.

## Integrated watch

Both native Old Town PORT sections (14 and 15, 1,852,106 triangles) sit 9,808.59 m aft of Ring One. The spindle points along +Y. The truss seat is at (−3030, 1750, 86) m. Loads clear the port toward −X then turn into the bore.

The [register](old-town-factories.csv) assigns 16 works to 19 lanes. Only the truss seat has a modeled opening. The other 18 positions are exterior staging coordinates. Visual acceptance is separate. FlightWeave guides two banks onto a frame. JetSelect advances each leg using achieved impulse. A 90 × 88 × 88 m static envelope cleared the seat by 6.84 m and Ring One by over 16 m. Check dynamic crossings at Ring Eight separately.

The foreman retains a 25-site window and permanent receipts. The same kit renders retired bays and inner rings. Only a local rehearsal accelerates time. A leading plus on the F2 lane marks PORT coordinates. Older checkpoints transfer fractional progress on changed legs once. The receiver and measured fit stay fixed.

Start the closing test with an empty pitch 12 (Bay 36). Require 43 deliveries including 29 armour lifts plus four local operations. Restart physics and Elixir during the magnet haul. Verify checkpoint recovery, exactly one receipt per operation and a moving workfront. [Next study](7b-drone-relief.md)

## Original commissioning trials

**Two independent powered commissions.** Give the foreman one standing instruction to extend the outer ring. Leave currency, motivation systems and a fixed production rate out of 7A. Use the [new Ring Eight parts exclusively](../decisions.md#016--ashgrove-grows-from-installed-parts). Old Town is being rebuilt separately.

## Mission Control

Open [Ashgrove](https://control.loom.voyage/ashgrove), then launch `Fly-Loom.cmd` in Perijove. The first Unreal grant starts the call. The hosted foreman tracks a truss for Bay 25 and a magnet for Bay 17. Closing Unreal puts flight on hold. Reopening joins that same job, including its completed state. Opening the web page grants nothing. The [pickup replay](https://control.loom.voyage/ashgrove?view=pickup) follows the recorded trial, with separate pad timestamps and fuel readings.

Argosy and Ashgrove share one flight checkpoint and one ActorSync session through the private network. Use Tab to switch, G to fly between them, or M for free flight. The first unified load reads the old `.ring.flight` once. The foreman continues to use `.ring.foreman`. Closing the camera view has no effect on the work. The production foreman takes over after the commissioned placements. See [decision 019](../decisions.md#019--one-live-universe).

## Front A

[Construction overview](https://control.loom.voyage/ashgrove) · [Truss delivery](https://control.loom.voyage/ashgrove?view=freight) · [Work orders](../../lib/loom/ring_line.ex)

The overview covers a finite worksite of 25 adjacent bays at one of the four advancing ends. The first 24 have an initial survey of installed parts. Bay 24 holds B1-0001. Bay 25 is the incoming B1-0002 at socket 01. It needs acceptance of the joint and clearance of every drone before the welder may start. No other ring receives jobs. The kit advances at 0.12 degrees per pitch. The native 63.443 m spacing places the magnet datum at about 30.29 km radius. Two 60 degree spans are the starting geometry.

The hosted survey retains every recorded bay and receipt. The original guided fixture run is an offline scheduling study. The live launcher has retired the cranes. Parts wait for a real delivery. A truss receipt records one pinned seam. The foreman assigns welding, inspection and the next freight route.

## Original short-range magnet trial

[City team handoff](7a-old-town.md) · [Bay 17](https://control.loom.voyage/ashgrove?bay=17)

The original OT_pack test cell was 330 m along +Y from the receiving saddle. It is an interface test. Old Town's eventual location is open. The finished magnet starts inside with a separate eight-vehicle crew. Loom issues OT_pack/17/001 to r8-pack-001. The moving body, including the eight DTs, starts at a provisional 176 tonnes. The pilot meters fuel from actual commands. There is no manufacturing clock, replenishment or shared drone pool yet.

The doors open. Each bank approaches the Y face at X ±10, Z ±5.4 with FlightWeave and small jets. The shoe moves for two seconds, the catch for 1.5. Only then may the main engines fire. JetSelect drives the compound body out to +100 m, across to the ring, down to the 26 m hold and into the receiver. Braking ends in a constrained seat once alignment, speed and angular rate pass. The drones reverse the 3.5 second attachment cycle, withdraw 12 m, then the G05 retainers and four pins close. Loom verifies a 1.5 mm position bound, speed, orientation, order and crew evidence before crediting both operations. The temporary hall uses analytical clearance checks and has no collision response. Receiver strength and exhaust impingement have not been certified.

Use 5 for the factory, 6 to follow the whole journey, 7 for the saddle and 9 for the locks. 4 shows the workfront, 8 the horn, and Left Ctrl plus 1–7 the detailed inspection sectors. 1 returns to the truss.

Rings One to Five collect, Six and Seven are closed and idle. The taper and inner pitch counts are provisional. Each inner ring has a detailed inspection sector and a lower detail circumferential model. No legacy whole-station mesh is loaded. The diagram in Mission Control shows the entire selected workfront. Its counts exclude the rest of the station.

## Pickup from the temporary rack

Launch `Fly-Ring-Pickup.cmd` in Perijove to start with eight free DT-01s. The previous `Fly-First-Commission.cmd` remains available for the shorter attached-start trial. Both launchers use the same local watch and continue through installation and withdrawal. Use one at a time. Press M to fly freely. During pickup hold 2 for the lower bank or 3 for the upper shoe.

The crew starts with no load. Its radio readback commits it to collect B1-0002. Each member has a permanent pad assignment for this job. FlightWeave guides the formation to eight points six metres off the truss and then along the pad normals. JetSelect has only the sixteen manoeuvring valves of each free drone. Each pilot integrates the achieved translation with a fixed approach attitude. In the final half metre it brakes against local position and closing speed. At less than 1.5 mm and 1.5 mm/s the drone holds position, extends the shoe for two seconds and closes the catches for another 1.5 seconds.

The chassis and eight member checkpoints share one ActorSync group. Stages 8 and 9 are acquisition and verification, ahead of the original stages 0 through 7. After the eight cumulative gram meters, each pickup sample stores one pad index, phase, milliseconds of shoe motion and three components each of pad offset and velocity in micrometres and micrometres per second. An interrupted approach restores those values. The guidance history is rebuilt from the restored motion.

Only the live physics owner can report all eight secured. The host checks pad identity, offsets, zero residual velocity, full lock travel, remaining reserve and stationary rack pose. It commits a separate secured receipt. The foreman records custody before it lets the truss pilot use the main bells. A later installation receipt still requires alignment and closed pins at the receiving joint. A pickup never adds a truss to the ring.

Run `node scripts/check_ring_fit.cjs "<Ashgrove studio directory>" "<path to DT01/Flight0.mesh>"` after the B1 hash check. It checks all eight flat pad faces and the extended shoe and catches. The solid B1 pad uses 1 mm of axial take-up with 117 mm of lateral catch travel. The recessed socket setting on other jobs would put the catches 79 mm through this face. The scene uses separate approach lanes, rack clearance bounds and a simplified contact constraint. Mesh collision, rotating approaches, load ratings and dispatch from arbitrary points remain open.

## Attached-start experiment

In Perijove, launch `Fly-First-Commission.cmd`. Its console follows the radio and cumulative fleet burn. Hold 2 for a follow view, hold 3 to inspect the joint, or press M to fly freely. The console and the camera observe the same load. Each new watch has an independent store. To continue a stopped watch use `Fly-First-Commission.cmd -Resume <previous-watch-name>`. The local world uses port 14474. This standalone trial is independent of the shared production watch.

The [foreman and crew](../../lib/loom/ring.ex) share the radio survey and airtime rules with the rest of Loom. One crew listens on 407.125 MHz. Each DT-01 needs more than 40 kg on its own gauge to offer service. This reserve and the 160 t truss mass are trial inputs. A completed readback authorizes the payload pilot. Unreal applies JetSelect's achieved force and torque to a single rigid body, updating mass as fuel burns. The [host](../../lib/loom/ring_host.ex) checks a live latch report against the granted body, order, fresh pose, alignment, speed and eight meters. Its durable receipt names the ring, socket, part and crew. [The watch](../../scripts/ring_watch.exs) projects that receipt into the installation record, including on recovery. Only after release do the eight pilots follow FlightWeave guidance along separate pad normals using their small jets. The crew stays committed until all eight have stopped within 35 mm of the 12 m clearance mark.

Use `node scripts/check_ring_watch.cjs <directory> [resumed-directory ...]` to review completed or interrupted local watches. It checks authority and fuel continuity and summarizes observed results, including an open job with zero receipts. The film clock starts at lift. The four transmissions occur before the first captured frame.

The first trial starts with the shoes locked. The body has an approximate inertia tensor, collision responses disabled and a tolerance-based capture. The retreat uses one translation axis per drone. The pin animation models locking without measuring structural loads. Reconnection restores the last committed flight sample and restarts local controller history. The next work includes swept clearance and independent departure.

Run `Fly-Ring-Front.cmd` in Perijove. The temporary freight rack and work platform expose `Freight_Seat`, `Freight_Clear` and `R8_Seat` for the next adapter. Their local separation is for inspection only. Keys 1–8 select independent poses. M toggles free flight. The models give the freight team room to work while the city is in development. Changing camera poses has no effect on custody or construction.

Start with one installed B1 truss and one available B1 truss within Loom. For the first flight trial the available part can begin in a supported hold with its eight DT-01s attached, awaiting authority to move. This initial condition lets us test the join without inventing a loading dock or claiming a pickup occurred. Allocate distinct persistent identities to the two trusses. Do not spawn a replacement at the seam.

The construction foreman knows the surveyed pocket and the installation record. When the pocket needs a chord, the foreman can broadcast a request. A crew that hears it can offer service based on its own availability, fuel and commitments. The foreman can grant one crew the job. A request, an offer, a grant and an installed part are four different facts.

## First experiment

Give two otherwise identical crews in separate runs the same request. In one run the foreman has already awarded the job to someone else. The crew has heard nothing about that award. Does it make the same offer? Can the foreman prevent a second grant? When a crew receives the answer, can Mission Control show which message informed its next choice?

Use the shared radio. Try a busy crew and an available crew. Leave the request open if nobody accepts. Check that overhearing a grant confers no authority and that a restart preserves a commitment. Record one installed identity only after valid physical evidence from Unreal. Replaying that evidence must leave the count unchanged.

Keep the clock, fuel cost and elapsed wait visible. Observe who gets the job and how long construction takes. [Decision 015](../decisions.md#015--test-what-an-actor-can-know-and-decide) explains what to assert across runs.

## One new seam

The first test advances toward local +X. The seated truss owns the four pins on its +X end. Bring the incoming eye into that fork. Close only the joined seam. Keep the exposed forks on the incoming truss open for the next commission. Report alignment, capture and load transfer before releasing the drone shoes. FlightWeave guides free drones. Once attached they supply main thrust to the payload pilot through JetSelect. Check clearance during release and allow the same time for release as attachment.

On acceptance, persist part identity, bay address, joined end and receipt. One chord advances the structure by one slot. The rest of the bay still needs its own work. Unoccupied slots remain empty in every view. On reload, build the scene from the same record. Treat a missing asset as a visible integration error. Avoid spawning the combined review scene, provisional bearing links, review backgrounds or the +220 m camera offset.

## Art and mechanical references

[Old Town freight brief](7a-old-town.md) · [B1 fit data](7a-b1.json) · [Receiving truss](https://loom.voyage/asset-diary/collimator/receiving-truss/) · [Ring Eight catalog](https://loom.voyage/wiki/collimator/#components)

Use the measured adjacent assembly transform, rotating the truss centre as well as its frame. The neighbour translation is relative to the seated magnet datum. Adding it directly to the truss centre would miss the joint. Test one seam before extrapolating around the ring. The truss envelope includes interlocking hardware, so two adjacent bounding boxes intentionally overlap. Check the actual mating surfaces, moving pin sweep, carrier clearance and exhaust paths before flight.

Run `node scripts/check_b1.cjs "<Ashgrove studio directory>"` from the repo to verify the asset hashes, all eight contact transforms, bounds across authored poses and the native neighbour transform against the checked-in data. This offline check complements the flight trial. Mass properties, latching under load and runtime collision still need validation.

## After commissioning

The unified watch retires the Argosy load rack and service-deck exercise. Retain the old vehicle ledgers and receipts, close any fixture berth claims and remove only their inactive ActorSync proxies. The Welder now works the receiving truss through the Ring Eight foreman's grant (lane 19). The ledger from the Argosy exercise is historical. It does not measure the new crew's burn.

A DT-01 bank attaches to a reusable lifting frame. Its telescoping grapple contacts the delivered part and withdraws after fitting. The frame returns to Old Town with the drones. Neither the frame nor its drones become part of the installed pitch. The original B1 commissioning bank leaves the view after withdrawal.

Advancing the working window preserves geometry. Beyond it, Unreal reuses the installed kit at the surveyed pitch transform with distance-based detail and the same spacing for chillers, districts and docks. The two starting spans use that same kit. This rendering choice must never generate an installation receipt.
