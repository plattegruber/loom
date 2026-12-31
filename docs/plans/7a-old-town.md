# Old Town · Freight interface for Ring Eight

**For the Old Town modeling team.** Keep designing the city from scratch. Reserve an open edge where a finished truss could be handed to eight DT-01s. A clear route off the city is the only layout request at this stage. The team has freedom over the architecture, site and visual design. The first local construction trial takes place at Ring Eight independently.

[B1 receiving truss](https://loom.voyage/asset-diary/collimator/receiving-truss/) · [DT-01](https://loom.voyage/asset-diary/drone-thruster/dt-01/) · [Machine-readable contact and fit data](7a-b1.json)

## Block out the departure

Picture a truss sitting outboard of a freight terrace. The crew approaches from above and below. Four drones on each side put their shoes on the frame. The supports give up the load. The truss clears the city without threading its engines through a doorway. An open cantilever is one way to stage this. A clear exterior transfer position is enough for now.

Use metres at unit scale. Centre a local frame on the truss. X runs along its length, Y across its width and Z through the two pickup faces. The local frame can turn as a unit to suit the city.

| B1 G05 v01 | Measured limits relative to truss centre |
| --- | --- |
| Length including the joint hardware | X −32.299 to +32.299 m, rounded out |
| Width | Y −12.36 to +12.36 m |
| Height including raised fittings | Z −11.22 to +12.11 m |
| Four shoe centres on each face | Each combination of X ±14 m and Y ±9 m at Z +11.22 or −11.22 m |
| Departure from each pad | Along its outward normal. The studio study tested 12 m of straight withdrawal. |

The nominal frame is 60 m long. The complete rigid article spans **64.60 × 24.72 × 23.33 m** including hardware. These are cargo dimensions only. Leave room for drones, moving shoes, bell tilt, maneuvering and exhaust. Avoid framing a door to these exact dimensions. Vehicle flight and plume clearance will be checked in Unreal.

## What to hand back

- During blockout, provide a single view with a dimensioned freight volume and an arrow showing the clear exit. Flag any conflicting structure before detailing it.
- If the freight area is included in this build, add an empty named `Freight_Seat` at the truss centre and `Freight_Clear` at a clear departure pose. Match local axes and give both unit scale. Keep the cargo and drones independent of the city mesh.
- If you add working supports later, separate moving pieces at their pivots. Show the loaded and withdrawn poses with all eight pickup paths open. We can decide on that hardware after the layout review.

The shared drive has the authoritative source under `04 Studio/Ashgrove/studio/handoffs/Receiving-truss-B1-G05-v01/`. Open `index.html` for Blender and OBJ links. Use `Contacts.csv` in that directory. Its first XYZ triplet is relative to the truss. The second locates the part at Ring Eight and has no bearing on Old Town’s placement. The DT-01 source is `02 Fleet/Drone Thruster/DT-01/DT-01.blend`. Mate the Grip marker to a pad, with the bell facing away from the load.

## Later modeling priorities

1. Review the freight supports once the city layout is clear. Commission a separate load cradle only if the existing design cannot physically support and release the truss.
2. Fit the existing Ring Eight carriage and rail against the advancing end before commissioning more worksite hardware. Keep the bearing bridge out until the seam locks and the drones clear.
3. When we start magnet handling, check the lifting fixture against the magnet’s own pickup points. The B1 eight-pad arrangement belongs to the truss. A heavy-lift fixture and its connection to the service deck remain open design questions.
