# 7C · The magnet works

## First live dispatch

The foreman reads the survey and the saddle receipt for Ring Eight. One carrier serves OT_pack. With several saddles ready it takes the earliest open bay in the current front. M8-36 names the winding for absolute Bay 36, even after the display advances. An existing pilot keeps its clearance across an upgrade. Its record is marked inherited. A survey is never credited as a newly measured saddle.

The request, offer and readback share the foreman’s transmitter with the truss crews on 407.125 MHz. No matching readback means no new lane 3 pilot. The same ActorSync order carries the bay and operation to Unreal. The existing Unreal pilot moves the model using JetSelect. Only the assigned physics owner can deliver the measured seating receipt. The pin crew on lane 21 has its own receipt. Only a home report makes the carrier available. [Mission Control](https://control.loom.voyage/ashgrove) shows the queue, selected bay and carrier state.

## Unreal flight record, 1 January 2027

The previous commissioning profile used roughly 432 kg per drone over a round trip. A DT-01 can carry 110 kg. The new profile uses the truss limits of 9.5 m/s in the bore, 2.4 m/s on the transverse leg and 1.05 m/s on short legs. Mass at launch is provisionally 176 tonnes with the crew. The existing solver meters the actual force allocation. Idle coasting is accelerated only on the isolated test host.

| Magnet | Loaded burn through seating | Total through home | Largest individual meter |
| --- | ---: | ---: | ---: |
| M8-36 | 101.121 kg | 121.754 kg | 15.219 kg |
| M8-37 | 100.698 kg | 121.332 kg | 15.167 kg |

Both received their retainers, both carriers returned, and the foreman requested M8-38. The accelerated watch reported no rejected samples. These are route measurements. The two hauls use the same crew. The first trial predated individual service for this crew.

## OT_pack crew service

The eight pilots are DT-01 8171 through 8178. The rig faces the factory at home and rolls into alignment clear of the door. The idle seat frame stays fixed for every destination. A home sample includes all eight cumulative engine meters. Loom books their readings once when the empty carrier stops. Each new duty uses the order number in the magnet book because an earlier saddle can become ready later. Use the pair of station and order for service. Two crews can have the same destination without sharing fuel or a return receipt.

The updated editor advertises D,7 after D,6. A compact Y record expands to N, separate from the truss M record. Pre-upgrade flights with only a group reading finish under their original rules. A metered home report holds lane 3 until the watch confirms settlement. All 56 meters, the 27 carrier samples, six truss cursors and a service checkpoint fit in the 1,024-byte field. [Carrier and checkpoint tests](../../test/magnet_works_test.exs).

### Refuelling trial

An isolated accelerated run began with 74 kg on 8171 and 110 kg on each other member. Bay 36 cost 8171 15.219 kg on the loaded and empty legs together. At 58.781 kg it had to top up. A first run paused in the bore because the controller still required an open factory door. We limited the interlock to exit and re-entry and restarted from that exact saved position.

| Observation | kg on board |
| --- | ---: |
| Connected to H02 | 28.269 |
| Saved during transfer | 32.269 |
| Pump stopped | 110.000 |
| Rejoined the correct mount | 80.739 |
| Home after Bay 37 | 65.573 |

The first four kilograms persisted. The pump completed the remaining 77.731 kg after restart. The reported return centre was (−3109.000, −126164.454, −30179.478) m with 1 mm/s residual speed. Truss pilot 8111 took the next turn. ActorSync rejected 32 acquisition attempts against stale revisions during the pump restart, then re-established all 16 grants. The final 8171 balance matches 74 + 81.731 − 90.158 kg. Keep monitoring reacquisition under load.

### A second bearing

A disposable watch started with the bridges in place and new saddle orders roughly a quarter-turn around the ring. The round trips to Bays 764 and 765 cost 15.159 and 15.213 kg per drone. All 56 records survived a fresh read. The crew retained 79.628 kg per tank after both hauls. At these four tested bays the 24 kg allowance leaves over 8 kg of margin against the highest observed individual reading. A fixed mounting frame keeps the shutter and service exit independent of a bay’s bearing.

### Service capacity and a tanker idea

The corridor reservation lasts from release at Old Town until reattachment there. A free berth cannot release the next drone by itself. A later sample had one truss drone refuelling, 39 waiting at their own mounts, and 16 available. No Skiff contested H02 during that sample. It was an accelerated experiment with similar starting levels, so the queue length cannot predict an ordinary shift.

The surveyed 8171 route is 145.068 km one way. Dividing each straight leg by its speed limit gives about 12.58 hours one way, before stops, alignment and delays. Pumping 81.731 kg at 2 kg/s takes about 41 seconds. Service travel consumed 59.773 kg, so the trip added only 21.958 kg to the returning drone. A proposed DT-01 tender should be judged by how much usable fuel reaches the works per trip, how many crews it frees, and how long the service route is occupied. Keep H02 for direct service. No dedicated tanker has been commissioned.

## Next checks

1. Continue to sample other bearings. Reserve 24 kg for the next lift and 40 kg for service. Charge actual readings only.
2. Walk the existing magnet from fabrication through its bay with the modeling team. Use Loom Asset Studio for any new machinery or asset changes. Verify pickup clearances, carrier alignment and visible pin closure before signing off the works.
3. In 7D apply the proven dispatch rules to the remaining factories with their own capacity and tooling. In 7E test power and coolant continuity across adjacent bays. A local fit leaves collection offline until the ring closes.
