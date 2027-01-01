# Old Town | DT-01 tanker study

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

## First physical trial

1. Give a tanker a persistent vessel, a pilot, a separately metered flight tank and a cargo tank that contributes to mass. Keep the cargo off the flight fuel ledger. Measure a loaded outbound and an empty return with JetSelect. Check the required range before setting hull size.
2. Let the foreman request service by radio for a home carrier. Bind the stop to its bed, duty and individual shoe identities. Agree on local service or H02 before a pilot departs. Preserve existing clearances. Recheck the roster and remaining stock at commitment.
3. For the art team, survey a clear approach to one parked carrier and the eight DT-01 fill interfaces before blocking out a hull. Compare a traveling service head and a short manifold. Show connection, flow and release in one legible view. Leave the outgoing load corridor clear. Use the Loom asset studio for every new part.
4. Require a physical coupling receipt from Unreal for each transfer. Loom debits the source as the receiver is credited, caps by elapsed pump time and remaining space, and persists the connection and cumulative quantity. Duplicate or stale receipts must move zero extra grams. On disconnect hold progress until physical authority returns.
5. Recheck the crew through ordinary dispatch. Measure time to the next actual pickup, subsequent duty burn and total delay to other customers. Keep direct H02 service available.

## Reproduce

Run `mix test test/tender_test.exs` for the checked-in replay. For other saved watches use `MIX_ENV=test mix run --no-start scripts/tender_trial.exs /path/to/argosy.json` with one or more existing snapshots. No live watch is started. The two pump columns above sum whole seconds per individual connection and exclude tanker loading, connection time and travel.
