# 7A · Who takes the first chord?

**Direction agreed. Unreal fit inspection available. Live commission pending.** Give the foreman one standing instruction to extend the outer ring. Leave currency, motivation systems and a fixed production rate out of 7A. Use the [new Ring Eight parts exclusively](../decisions.md#016--ashgrove-grows-from-installed-parts). Old Town is being rebuilt separately.

Run `Fly-Ring-Front.cmd` in Perijove. The temporary freight rack and work platform expose `Freight_Seat`, `Freight_Clear` and `R8_Seat` for the next adapter. Their local separation is for inspection only. Keys 1–8 select independent poses. M toggles free flight. The models give the freight team room to work while the city is in development. Changing camera poses has no effect on custody or construction.

Start with one installed B1 truss and one available B1 truss within local radio range. For the first flight trial the available part can begin in a supported hold with its eight DT-01s attached, awaiting authority to move. This initial condition lets us test the join without inventing a loading dock or claiming a pickup occurred. Allocate distinct persistent identities to the two trusses. Do not spawn a replacement at the seam.

The construction foreman knows the surveyed pocket and the installation record. When the pocket needs a chord, the foreman can broadcast a request. A crew that hears it can offer service based on its own availability, fuel and commitments. The foreman can grant one crew the job. A request, an offer, a grant and an installed part are four different facts.

## First experiment

Give two otherwise identical crews in separate runs the same request. In one run the foreman has already awarded the job to someone else. The crew has heard nothing about that award. Does it make the same offer? Can the foreman prevent a second grant? When a crew receives the answer, can Mission Control show which message informed its next choice?

Use the existing local radio range. Try a busy crew and an available crew. Leave the request open if nobody accepts. Check that overhearing a grant confers no authority and that a restart preserves a commitment. Record one installed identity only after valid physical evidence from Unreal. Replaying that evidence must leave the count unchanged.

Keep the clock, fuel cost and elapsed wait visible. Observe who gets the job and how long construction takes. [Decision 015](../decisions.md#015--test-what-an-actor-can-know-and-decide) explains what to assert across runs.

## One new seam

The first test advances toward local +X. The seated truss owns the four pins on its +X end. Bring the incoming eye into that fork. Close only the joined seam. Keep the exposed forks on the incoming truss open for the next commission. Report alignment, capture and load transfer before releasing the drone shoes. FlightWeave guides free drones. Once attached they supply main thrust to the payload pilot through JetSelect. Check clearance during release and allow the same time for release as attachment.

On acceptance, persist part identity, bay address, joined end and receipt. One chord advances the structure by one slot. The rest of the bay still needs its own work. Unoccupied slots remain empty in every view. On reload, build the scene from the same record. Treat a missing asset as a visible integration error. Avoid spawning the combined review scene, provisional bearing links, review backgrounds or the +220 m camera offset.

## Art and mechanical references

[Old Town freight brief](7a-old-town.md) · [B1 fit data](7a-b1.json) · [Receiving truss](https://loom.voyage/asset-diary/collimator/receiving-truss/) · [Ring Eight catalog](https://loom.voyage/wiki/collimator/#components)

Use the measured adjacent assembly transform, rotating the truss centre as well as its frame. The neighbour translation is relative to the seated magnet datum. Adding it directly to the truss centre would miss the joint. Test one seam before extrapolating around the ring. The truss envelope includes interlocking hardware, so two adjacent bounding boxes intentionally overlap. Check the actual mating surfaces, moving pin sweep, carrier clearance and exhaust paths before flight.

Run `node scripts/check_b1.cjs "<Ashgrove studio directory>"` from the repo to verify the asset hashes, all eight contact transforms, bounds across authored poses and the native neighbour transform against the checked-in data. This is an offline check. Flight, mass properties, braking authority, latching under load and runtime collision still need rehearsal.
