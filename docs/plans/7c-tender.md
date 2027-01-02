# Old Town | DT-01 fuel service

## First operating watch

**2 January 2027.** With the B2 receiver available in Unreal, open [Ashgrove in Mission Control](https://control.loom.voyage/ashgrove#yard-fuel). The supplier rows show the tankers’ current loads. Expand the radio exchange to compare what the pilot heard, its estimated return and the grant. Estimated fuel and actual meter readings can differ. Earlier builds retain the previous H02 route. A pilot already flying there completes its visit.

DT-01 8171 started from the magnet carrier with 58.781 kg in three isolated, accelerated Unreal sessions. All three returned to the same mount. The only deliberate change was which tanker loads were available.

| Available | Pilot chose | Outbound burn | Transferred | Total burn | Home |
| --- | --- | ---: | ---: | ---: | ---: |
| Both tankers and H02 | Keel | 14.433 kg | 65.652 kg | 28.988 kg | 95.445 kg |
| Fork and H02 | Fork | 14.289 kg | 65.508 kg | 29.412 kg | 94.877 kg |
| H02 | Argosy | 30.512 kg | 81.731 kg | 60.283 kg | 80.229 kg |

Each new hull arrives once with opening inventory. We assume 35 and 39 tonnes dry, 4 tonnes of flight propellant apiece, and 2 and 4 tonnes of deliverable cargo. A single pilot uses the existing Radio scheduler on a dedicated service net. Departure requires a completed readback. The H02 holding point still requires its local berth clearance. A mobile provider stays on station through release. An unknown wait cannot win an offer. If none qualifies, the drone holds at home and calls again after 60 seconds.

The watch pays whole seconds of measured connection at 2 kg/s and clips the final payment to tank capacity or cargo remaining. A mobile receipt must match the provider, request, pilot, position, seated head, open valve and speed. The journal keeps the paid-through second. Wall time alone cannot move fuel. Flight checkpoint records G and H expand to the original R and J rows before the receipt checks.

We restarted both applications from a Fork checkpoint after the first five paid seconds. The docked pilot resumed at leg 8. The uninterrupted and restarted sessions finished with exactly 3,934,492 g of cargo in Fork and 94,877 g aboard the drone. A separate migration trial finished the H02 trip already issued on the old watch before calling for fresh offers.

**Limits.** There is one departure corridor. Both stations use surveyed points near Old Town. The provisional speed and burn allowances guide the choice and the engine meters settle it. Below 40 kg of cargo, a released tanker heads to the H01 exterior hold. Both pilots now complete the return to Old Town.

## Loading at H01

Keel and Fork share H01 with the rest of the berth register. A call from the outside hold begins a request, clearance and readback. Argosy reserves the missing cargo and flight fuel plus up to 300 kg of approach margin. The physical grants are exclusive through withdrawal. H02 can serve a drone independently.

A handle stood 19 mm proud of each inlet. Both tankers now carry the existing B2 cartridge at the cargo inlet. Fork uses the upper boss. The Unreal survey sampled 580 door poses and 1,741 arm poses. Tests with the shutter closed and an obstruction in the arm path both detected contact.

Loom requires a stopped tanker, the open door, full arm extension, a gap no larger than 2 mm, and an initial contact report at zero elapsed seconds. Cumulative coupled seconds pay one pump at 2 kg/s. The pilot reserve fills first. Duplicate seconds and time spent disconnected earn nothing. The extended I record carries contact evidence in the ActorSync field. L1 identifies a capable client.

Both pilots started the accelerated rehearsal at their Old Town stations with empty cargo and full flight tanks. These are measurements from the isolated watch. They do not predict the rate of demand on a normal shift.

| Pilot | Burn to hold | Further burn to seat | Cargo filled | Argosy debit | Flight fuel back on station |
| --- | ---: | ---: | ---: | ---: | ---: |
| Keel | 324.098 kg | 36.462 kg | 2,000 kg | 2,360.560 kg | 3,620.955 kg |
| Fork | 357.194 kg | 68.004 kg | 4,000 kg | 4,425.198 kg | 3,535.255 kg |

A restart at 60 paid seconds on Keel recovered Fork's waiting order and matched both uninterrupted final meters to the gram. A simultaneous H02 customer had a different amount of wall time at the pump. Compare customers individually in the [actor journal](../../RUNNING.md#actor-journal). The isolated test does not establish long-run throughput or autonomous station selection.

## Original sizing study

**Proposal, 1 January 2027.** Try 2,000 kg of deliverable cargo, with a separate flight tank. This is a size to test. The calculation in [Mission Control](https://control.loom.voyage/ashgrove#yard-fuel) cannot reserve a berth, change an order, move a drone or dispense fuel. H02 remains the physical service route. Skiff traffic and both craft capacities stay as they are.

## How much fuel buys another trip?

In the accelerated Fuel03 watch, DT-01 8111 was at H02 and seven of its crewmates waited at Bed 18. Four other crews had all eight members home and waiting. The calculation excludes Bed 18 until the last member is physically home. A grant or a full tank cannot stand in for arrival.

| Factory bed | Top up for one duty | Fill the waiting drones |
| --- | ---: | ---: |
| 16 | 80.562 kg | 400.562 kg |
| 15 | 81.004 kg | 401.004 kg |
| 17 | 81.005 kg | 401.005 kg |
| 14 | 142.118 kg | 430.118 kg |
| **32 drones** | **384.689 kg** | **1,632.689 kg** |
| Serial pump time at 2 kg/s | 3 min 28 s | 13 min 52 s |

The [estimator](../../lib/loom/tender.ex) considers only complete home crews with a common duty receipt. Each seeking drone receives its own shortfall to the next duty plus its 40 kg reserve, or its own deficit to 110 kg. Ready members receive nothing. A private copy must pass the eight-member dispatch check. The estimate spends the lesser of the proposed payload and the stock left after Argosy's existing grants and queued customers. Smallest whole-crew orders first maximize the number clearing this fuel check. That comparison supplies no queue policy for a future live pilot. An expensive crew could starve under repeated cheapest-first dispatch.

| Delivered capacity | Crews ready after top-ups | Crews ready after full fills |
| --- | ---: | ---: |
| 250 kg | 3 | 0 |
| 500 kg | 4 | 1 |
| 1,000 kg | 4 | 2 |
| 1,500 kg | 4 | 3 |
| 2,000 kg | 4 | 4 |

**Repeat the last duty.** For each of the 32 pilots we subtracted the Fuel02 cumulative meter from Fuel03, checked the delta against fuel remaining and [saved the readings in grams](../../test/fixtures/old_town_meter_delta.csv). The [replay](../../test/tender_test.exs) debits a separate cargo tank, dispatches copies of these crews and applies the corresponding measured burns. With short fills all 32 needed service again, totaling 812.577 kg for another duty. With full fills all 32 still passed their fuel checks. A different destination, mass, or thrust profile will change those burns.

At 2,000 kg the full service leaves 367.311 kg. The seven waiting at Bed 18 were short 357.698 kg in total. They would fit with 9.613 kg to spare if 8111 comes back ready and the seven readings stay unchanged. This is a conditional fifth stop. Never count it in the current result.

Other saved checkpoints gave 1,238.819 kg for three complete crews at Mag01 and 1,633.065 kg for four at Mag02. These are overlapping engineering trials. They cannot establish arrival frequencies.

## Is one tanker enough?

[Turnaround trials, crew delays and the 3,500 kg alternative](7c-turnaround.md)

Travel dominates the [H02 route](7c-magnet-works.md#service-capacity-and-a-tanker-idea). The magnet rack's 145.068 km one-way route gives a scale for a trial. The drone's own out-and-back took at least 25.16 hours by segment limits. A larger ship requires its own route and propulsion budget.

One duty at all seven current crews budgets 1,664 kg (five regular truss beds at 240 each, Bed 14 at 272 and the magnet at 192). A 2,000 kg hold covers one such round. At an illustrative 14 hours per round, that means roughly 119 kg/hour. A tanker delivering its entire hold would need a cycle under 16.83 hours to keep up, including loading, mooring and returns. Over 290.136 km that already calls for about 4.8 m/s average before adding detours and stops. Recalculate with measured production rates and flight times as the front moves. Include the tanker's own fuel, time at Argosy, service dwell and clearance delays. A drone-speed tanker could miss this target even with room to spare.

## Choosing a fuel stop

**Design, 1 January 2027.** [Decision 029](../decisions.md#029--each-dt-01-chooses-its-own-fuel-stop) replaces the foreman ordering a whole crew visit. The earlier crew calculations remain sizing experiments. The current [drone pilot](../../lib/loom/rim_drone.ex) can detect a shortfall. [Relief](../../lib/loom/rim_visit.ex) and [quay radio](../../lib/loom/quay_radio.ex) still implement the direct Argosy trip.

1. **Need.** Once safely released from its duty, the DT-01 knows its measured fuel, home mount, expected next duty burn and reserve. It asks for service over the existing radio. Old Town can announce demand without committing any pilot.
2. **Supply.** Keel and Fork seek clear holding points near reported customers. Each advertises its position, available quantity, expected wait and how long it can hold that position. Argosy can quote direct H02 service. Replies consume radio time. A busy tanker can report its expected return. An unknown return time gives the drone no basis for promising an early turn.
3. **Choice.** Estimate travel, waiting until the offered slot, coupling, pumping, release and return to the same mount. Count a queue that clears in transit only once. Check outbound reach and whether the offered quantity leaves enough after the return for duty and reserve. Reserve is a planning margin. Zero fuel still does not disable thrust. Prefer the earliest credible ready time, then lower predicted fuel burn. A short wait for a known tanker can win. Argosy can win even with a tanker on station. If no usable offer is known, hold safely, explain why and reassess on new information or a scheduled radio check.
4. **Commit.** Ask only the chosen provider for a grant. One drone has at most one grant. The provider checks stock and berth availability at acceptance, holds the rendezvous and refuses competing claims on the same resource. A declined or expired offer calls for a fresh comparison. Once cleared, finish the visit or explicitly cancel before switching. A request or quote moves no fuel.
5. **Reload.** After honouring commitments and disconnecting, an empty tanker withdraws availability, requests an Argosy bay and queues for clearance. Its pilot handles the trip. Only a measured refill restores cargo. It can then choose a new holding point using fresh demand. No scripted alternation between Keel and Fork.

Mission Control should expose the observations and their ages, predicted time back ready, fuel remaining after return, the chosen option and any reason to wait. A replay with identical observations should explain the same choice even if unheard stock or queues differ. Check that two pilots cannot both claim the last slot, that revised offers can change an uncommitted choice, and that an Unreal restart preserves a committed visit and the pump ledger.

## First physical trial

1. Give each tanker a persistent vessel, pilot, separately metered flight tank and cargo tank that contributes to mass. Measure loaded and empty legs with JetSelect.
2. Survey safe parking away from the freight lane and a compatible reload bay at Argosy. H01 passed the isolated two-vessel test. Keep H02 for direct DT-01 visits. Use radio offers and one accepted rendezvous per drone.
3. Use one DT-01 inlet for Keel, Fork and H02. Prove the shoe carries the load before the dispenser travels, verify connection and withdrawal before release, then check the larger tanker-to-Argosy loading interface separately. Use Loom Asset Studio for every new part.
4. Require a physical coupling receipt from Unreal for each transfer. Loom debits the source as the receiver is credited, caps by elapsed pump time and remaining space, and persists the connection and cumulative quantity. Duplicate or stale receipts must move zero extra grams. On disconnect hold progress until physical authority returns.
5. Recheck the crew through ordinary dispatch. Measure time to the next actual pickup, subsequent duty burn and total delay to other customers. Keep direct H02 service available.

## Reproduce

Run `mix test test/reload_test.exs test/tanker_clearance_test.exs test/mobile_service_test.exs` for the operational checks. Run `mix test test/tender_test.exs` for the checked-in replay. For other saved watches use `MIX_ENV=test mix run --no-start scripts/tender_trial.exs /path/to/argosy.json` with one or more existing snapshots. No live watch is started. The two pump columns above sum whole seconds per individual connection and exclude tanker loading, connection time and travel.
