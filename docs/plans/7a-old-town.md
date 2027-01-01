# Old Town · sixteen factories for Ring Eight

**Integrated survey, 1 January 2027.** See the [current placement](7a-ashgrove.md#integrated-watch). The PORT exterior replaces temporary works.

## Original brief

**First review requested from the city team** — a district plan with sixteen labelled factory sites, plus one working blockout of the magnet works. Send the plan and the magnet gate in closed and open poses before detailing. The active Unreal scene uses stand-ins. Choose the city layout, architectural style and distances.

[Magnet clearance drawing](old-town-magnet.svg) · [Factory register](old-town-factories.csv) · [B1 contact data](7a-b1.json) · [Construction plan](7a-ashgrove.md)

![Unreal blockout with both leaves retracted and the load on its cradle](old-town-blockout.jpg)

*Temporary Unreal clearance test. The team owns the architecture. The white roof stripes and shipping-cell proportions outside the opening are expendable.*

![Dimensioned plan and section of the departure opening](old-town-magnet.svg)

## What should read on camera

Somewhere in the city a seam of amber lights wakes up. The roof splits. A copper magnet sits in a dark dispatch cell with clear space along both flanks. Eight DT-01s approach, grip it and lift it through the opening. A camera on the sill sees the underside slide overhead. The bay goes dark behind the departing load. At the ring the receiver closes around it. The same part stays there.

Each **product family** has its own factory, own dispatch point and independent door and lighting controls. Use the sixteen stable IDs in the register. Both bridge halves come from the bridge works. The armour works produces the frame and its 29 tray variants. The saddle works supplies the jaws and pins with the saddle. The test shop produces hardware. The continuity test itself, welding, scanning and locking are work at the destination. The camp and carriage are reusable equipment. Avoid a generic launch hall shared by the entire city.

Factories can share utilities, roof modules and architectural language. Make them legible from orbit through proportion and process. A long truss hall, a deep magnet pit, folded radiator racks and a lit district outfitting dock should look different in silhouette. Give the approach side light and a dark interior for contrast. Concentrate detail at the threshold, track pockets, service access, lights, stops and cargo supports. A human-sized access door or grated catwalk belongs in the same shot as the load. Keep the departure volume free of overhead cranes, cables, pipes, signs and scenery.

## Magnet works · first physical interface

All figures below are metres in the factory's local frame, before the Blender to Unreal conversion. Origin is the centre of the seated **cargo**. X follows its long axis, Y crosses the two drone banks, +Z points out to space. The entire factory can be rotated in the city. The dimensions are the current integration proposal. Keep the clear volumes or send an alternative for a swept test before final surfacing.

- The approved R8-pack is **46 × 10 × 18**. Use one linked proxy only in a review collection. The cargo and drones are spawned separately at runtime. Keep their scale at one.
- Use a **60 × 64 clear aperture** in the XY plane at Z = +17. Split the roof along X = 0. Slide each half outward in X until its inner edge clears ±30. Allow a pocket for each leaf, roughly 31 m plus stops. This gives a nominal 122 m overall roof span including pockets. Two telescoping leaves per side are fine if their travel is supplied.
- Leave X ±30, Y ±32 open from Z = −9 up to +60. Only the shut doors may cut this volume. At Z = −9 support the pack from underneath. No side clamps across the two Y faces. Park eight drones in the free side galleries, four per side. Each drone needs a 12 m straight approach along its face normal. The trial contact points are X ±10, Y ±5, Z ±5.4, relative to the pack. These are **trial** points. Do not drill the hero asset or add B1 sockets.
- Reserve a straight approach above the roof through Z = +100, then a turn into an open flight lane. Keep the marked plume corridors clear of balconies and other outlets. Separate neighbouring simultaneous exits or mark a shared traffic lane for scheduling. Provide a simple collision proxy for every solid intrusion. No modeler needs to solve the flight.
- Preserve the ring team's independent receiver. The 46 m load seats on ceramic pads, the drones clear, the two retainers close and four witness pins drive home. The factory has no part in that final animation.

**Lessons from flight tests.** The original 7.4 m vertical spacing between adjacent drones left no room beyond FlightWeave's required separation. Keep the revised 10.8 m pitch. Allow the *entire width of each leaf* to disappear into its pocket. Half travel obstructs the pack ends. The temporary rig travels 30.48 m per side. Its gate controller checks the opening from the moving meshes. At full travel the 46 m article has 7 m to spare at each end inside the 60 m throat. A full plume and moving-structure check still belongs to the city integration.

## Every factory handoff

Use the same names under each unique root, with the factory ID in place of the example. On export preserve local matrices, pivots, metre units, handedness notes and applied scale. Mark all review-only geometry as excluded from the runtime collection.

| Name under OT_pack | Purpose |
|---|---|
| Freight_Seat | Finished product origin and orientation in the rack |
| Freight_Clear | Safe departure pose on the exit normal with the **whole** load clear |
| Gate_L, Gate_R | Separate rigid meshes with closed and open transforms, stops and time in seconds |
| Lamp_Hold, Lamp_Clear, Lamp_Work | Separately addressable emissive groups for warning, permission and interior light |
| Keepout_Solid, Keepout_GateSweep | Simple collision shapes for fixed and moving structure |
| Lane_Exit, Lane_Return | Non-rendering direction markers for the load and returning drones |
| Camera_Sill | Optional suggested composition with a human scale reference |

Deliver a .blend with source collections, a lightweight export, transforms for all moving groups, parent and socket list, and a plan plus side section showing the loaded, fully open and clear poses. Flag any mirrored or nonuniform transforms. Never bake the drones, cargo, plumes, status lights or flight timing into the city. Drive doors and visual signals from Unreal. Loom owns output queues, reservations and permission to depart. Check simultaneous neighbouring egress at blockout.

## Truss factory · second interface

Keep the [B1 receiving truss](https://loom.voyage/asset-diary/collimator/receiving-truss/) departure open on both Z faces. The article including joints spans **64.60 × 24.72 × 23.33 m**. Use the measured grip planes at Z ±11.22 with X ±14 and Y ±9. Leave 12 m of withdrawal beyond each drone's attached origin. A narrow central cradle and split or retractable floor leave the underside accessible. Reserve at least 76 × 42 m across the exit and 30 m on both Z sides for the initial check. Allow additional space for the approach fan. Keep the active truss origin at the frame datum, including the asymmetric hardware. Do not use the magnet layout here.

## Source and scope

The synced source lives under `Loom/04 Studio/Ashgrove/studio/handoffs`. See `Ring-Eight-G05-v01`, `Magnet-and-supports-G05-v01` and `Receiving-truss-B1-G05-v01`. Dimensions in the register describe the current geometry. In particular, deployed spans and distributed services are not necessarily shipping sizes. Block out flexible service envelopes for the other factories. Wait for a per-product pickup and exhaust check before freezing any other door size. No changes requested to the historic station, ring curvature or finished component masters.
