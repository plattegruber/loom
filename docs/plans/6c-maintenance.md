# 6C · Second shift

[Mission Control](https://control.loom.voyage/works) · [Decision 008](../decisions.md) · [Tests](../../test/maintenance_test.exs)

A Welder runs a bead across one of two seams on Argosy's exterior service rack. Three DT-01s load the joints on two rows of pads. Every pad and seam keeps its most recent signed order and time. Jobs alternate between the two rows. This first commission exercises maintenance and fueling together. Structural wear and repair scheduling from actual damage remain future work.

| Craft | Dry mass | Capacity | Reserve trigger | Lane | Transfer | Next routine call after sign-off |
| --- | ---: | ---: | ---: | --- | ---: | ---: |
| Welder 01 | 579,000 kg | 6,000 kg | 2,400 kg | H01 | 40 kg/s | 25 min |
| Each of three DT-01s | 4,390 kg | 110 kg | 40 kg | H02 | 2 kg/s | 5 min |

These are commissioning settings. The first tanks start at 2,410, 36, 106 and 94 kg with calls already in progress. The first two machines should finish safely, clear the rack and request fuel. A drone may complete an existing lock below reserve. A second low drone waits at its own stand until its teammate returns. No budget creates fuel. A zero gauge retains emergency mobility under Loom's existing rule. Service can bring a scheduled call forward.

## Authority and costs

- The watch owns orders, team membership, assignments and the common stock ledger. One order per craft changes its token on each leg. The last signed receipt per fixture bounds storage. No process per faraway drone is needed.
- The six hangars remain open to Skiffs. H01 and H02 are the currently surveyed tool connections and H03 can also serve Dredgers. A request may pass an older request whose compatible lane is occupied. A compatible approach reserves a full tank as its worst case, then only the unpumped balance after contact. No credit on arrival by timer. A withdrawn arm alone cannot release a lane.
- ActorSync carries one works entity per local machine, a Loom-written order and two cumulative Unreal meters in kg. Loom commits positive deltas in grams exactly once. A contemporary motion sample, grant and leg token must agree. The watch rejects a miss of 4 cm or more, excess velocity or wrong attitude. A grant loss freezes flight. Already seated pumps can continue by wall clock.
- FlightWeave coordinates the three local drones with distinct approach positions at 20 Hz. Locked and docked peers become contacts. Other traffic relies on service reservations and the approach layout. This is a small fixed crew, with no general routing through arbitrary traffic yet.
- JetSelect uses dry mass plus remaining fuel and charges actual nozzle flow. Free drones use maneuvering jets only. The fixed pad reacts the load during a lock. The single main engine ramps to 32 kN, holds and ramps down for a nominal 128 kN·s pulse. Unreal requires over 110 kN·s per continuous lock. Loom separately checks for fresh main flow at 82 km/s effective exhaust velocity. A retry consumes fuel but cannot produce two jobs.
- The Welder uses its own pilot, limited to 0.65 m/s at the rack and 1.1 m/s on service legs. Approach, torch, release and both trips require real flight. The coupler must be within 12 mm of the arm and the door fully open before a dock receipt. Clearance checks use the open station triangles and swept envelopes, separately from articulated arm contact. This is a controlled approach with collision response off.

## Rehearsal

Press **J** to follow the Welder and **K** to cycle the three DT-01s in the live Unreal watch. **M** toggles free flight. In Works the card shows the upcoming fixture even while refueling. Follow the last receipt to distinguish work already performed.

Run the repository check suite with mix check. The Perijove FirstContact/Works rehearsal includes the host and Windows runner used with a separate watch, eight mail Skiffs and four maintenance bodies. It uses the FirstBroadcast staging layout, local UE 5.9 and a disposable key. The fast take uses a fixed physics step. Film frames can be slower to capture than wall time. Pump clocks and scheduled calls continue on the host, so the film is unsuitable for measuring real-time FPS or daily demand.

The release check is two different signed fixtures per machine, H01 and H02 visits on the same watch without duplicate transfers, proof of both meters, and no change to service order identity across a restart. A different craft can continue working during a transfer. See the automated tests for stock starvation, double reserve calls, missed poses, replayed meters and mid-pump recovery.
