# 6B · From catch to tank

[Mission Control](https://control.loom.voyage/refinery) · [Plant](../../lib/loom/refinery.ex) · [Acceptance tests](../../test/refinery_test.exs) · [Decision log](../decisions.md)

## Who owns each change

| Owner | Authority |
| --- | --- |
| Dredger and ActorSync | A confirmed crossing supplies the catch ID, measured mass, composition and acceptance timestamp in milliseconds. A repeat cannot create a second lot. |
| Argosy watch | Holds the persistent processing line. Existing 6A receipts keep their original acceptance time. On upgrade, the watch schedules each unbooked receipt once. |
| Refinery | Reserves the next available interval, produces a measured yield on completion and transfers in arrival order. A full tank can hold up delivery while the next lot processes. |
| Tank and berth register | Count only fuel inside TK-01. Deposits can clear the queue. In a physical watch the vessel must still prove its approach, docking and departure. |
| Mission Control | Shows the schedule, composition, pending product and unreserved stock. The three-minute forecast includes scheduled output. The Quay test refill is explicitly separate. |

## First calibration

A single line processes 100,000 kg per 72 hours. Round the acceptance instant and duration up to whole seconds to prevent early completion. Queue by acceptance time, breaking ties with catch ID. Pin start, finish, efficiency and mass estimates on booking. A new calibration affects only new bookings.

Convert input to grams. Round recoverable mass to the nearest gram, then take 75% of that amount rounded down to grams. The rest of the input is inert material and process loss. Before completion all output figures are estimates. On completion, credited grams plus pending grams plus residue must equal the measured input.

Split Keel ICE-0001 weighs 146,631.491 kg. Recoverable content is 87,978.895 kg. The expected fuel is 65,984.171 kg. The remaining 80,647.320 kg consists of 58,652.596 kg of inert material and 21,994.724 kg of process loss. Start and finish times are UTC on the station clock.

## Recovery and limits

Each portion is identified by the catch ID and the cumulative number of grams delivered. The latest portion and cumulative counter share a snapshot with the tank, batch sequence and berth assignments. Earlier portions are compacted into the counter. The watch commits by file replacement. A retry resumes at the saved offset and cannot spend reserved fuel. A 100 tonne lot at 60% recoverability yields 45 tonnes. At 48 tonnes in a 60 tonne tank, only 12 tonnes enter. The other 33 tonnes stay pending.

The tests exercise a missed completion during a host outage, a repeat restart, two lots awaiting space, both pump types, fractional headroom, a zero-yield catch and a forecast crossing completion. A missed deadline catches up at the next watch tick or startup. A renderer outage never moves a ship.

Intermediate storage and the raw queue currently have no capacity limit. One line may fall behind arrivals. A shortage can stall the quay for days. Use the measured backlog and consumption to tune plant count, storage, fleet cadence and rationing before adding more customers.
