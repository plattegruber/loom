# 6B · From catch to tank

[Mission Control](https://control.loom.voyage/refinery) · [Plant](../../lib/loom/refinery.ex) · [Acceptance tests](../../test/refinery_test.exs) · [Decision log](../decisions.md)

## Who owns each change

| Owner | Authority |
| --- | --- |
| Dredger and ActorSync | A confirmed crossing supplies the catch ID, measured mass, composition and acceptance timestamp in milliseconds. A repeat cannot create a second lot. |
| Argosy watch | Holds 24 persistent processing lines. Existing 6A receipts keep their original acceptance time. On upgrade, the watch schedules each unbooked receipt once. |
| Refinery | Reserves the next available interval, produces a measured yield on completion and transfers in completion order, breaking ties by receipt time and ID. A full tank can hold up delivery while the next lot processes. |
| Tank and berth register | Count only fuel in the connected bank. Deposits can clear the queue. In a physical watch the vessel must still prove its approach, docking and departure. |
| Mission Control | Shows the schedule, composition, pending product and unreserved stock. The three-minute forecast includes scheduled output. The Quay test refill is explicitly separate. |

## First calibration

Each of 24 lines processes 100,000 kg per 72 hours. Round the acceptance instant and duration up to whole seconds to prevent early completion. Queue by acceptance time, breaking ties with catch ID. Pin start, finish, efficiency and mass estimates on booking. A new calibration affects only new bookings.

Convert input to grams. Round recoverable mass to the nearest gram, then take 75% of that amount rounded down to grams. The rest of the input is inert material and process loss. Before completion all output figures are estimates. On completion, credited grams plus pending grams plus residue must equal the measured input.

Split Keel ICE-0001 weighs 146,631.491 kg. Recoverable content is 87,978.895 kg. The expected fuel is 65,984.171 kg. The remaining 80,647.320 kg consists of 58,652.596 kg of inert material and 21,994.724 kg of process loss. Start and finish times are UTC on the station clock.

## Recovery and limits

Each portion is identified by the catch ID and the cumulative number of grams delivered. The latest portion and cumulative counter share a snapshot with the tank, batch sequence and berth assignments. Earlier portions are compacted into the counter. The watch commits by file replacement. A retry resumes at the saved offset and cannot spend reserved fuel. A 100 tonne lot at 60% recoverability yields 45 tonnes. At 48 tonnes in a 60 tonne tank, only 12 tonnes enter. The other 33 tonnes stay pending.

The tests exercise a missed completion during a host outage, a repeat restart, two lots awaiting space, both pump types, fractional headroom, a zero-yield catch and a forecast crossing completion. A missed deadline catches up at the next watch tick or startup. A renderer outage never moves a ship.

Intermediate storage and the raw queue currently have no capacity limit. Persistent surpluses will accumulate. Revisit intake scheduling and finite storage before adding more customers.

## Opening inventory and demand

The live application connects ten 60 tonne spheres as one 600 tonne gauge. It keeps the original tank balance and commissions nine full spheres once, adding 540 tonnes of opening stock. A fresh station has 588 tonnes. A restart adds nothing. This supply is independent of receipts, batch numbers and the test refill. The isolated single-tank fixture still exercises overflow. The original pre-parallel bookings stay on line 1 with all dates and amounts intact. New receipts take the earliest available line. Neither the per-line speed nor the yield changed.

Run `mix run --no-start scripts/fuel_balance.exs` for a reproducible 30-day sensitivity study. Each scenario uses 250 seeds, the real admission catalog and return gap, one local Dredger at a time, a fixed local visit duration, and a 12 tonne order debited at acceptance. The 2.19 hour mean gap **starts after departure**. In this projection the original tank starts empty and excess product beyond the bank is discarded, deliberately understating cover. The model assumes continuous operations and a constant aggregate Skiff draw. It does not run Unreal or predict outages.

| Hours per visit | Skiff tonnes per day | Mean catches per day | Mean output tonnes per day including startup | Lowest first-day stock, t | Lowest 30-day balance, t | Shortfalls in 250 |
| --- | --- | --- | --- | --- | --- | --- |
| 1.5 | 40 | 6.53 | 287.17 | 368 | 8.51 | 0 |
| 2 | 30 | 5.75 | 255.61 | 402 | 72.22 | 0 |
| 2 | 40 | 5.75 | 255.61 | 392 | 28.30 | 0 |
| 2 | 50 | 5.75 | 255.61 | 382 | −15.61 | 1 |
| 3 | 40 | 4.64 | 206.69 | 416 | 110.72 | 0 |
| 9 | 40 | 2.16 | 95.92 | 464 | 224.54 | 0 |
| 18 | 40 | 1.19 | 53.31 | 488 | 225.53 | 0 |

A negative balance measures unmet demand. The runtime never dispenses stock below zero. With two-hour visits and 40 tonnes per day of mail traffic, the Dredgers also draw about 69 tonnes per day. The 18-hour case runs near or below replacement despite surviving its first month.

## Why speed matters on the quay

Unreal retains the 10,800 kg dry hull, variable parcel mass, 200 kg tank and effective exhaust velocity of 4,200 m/s including oxidizer. A controlled 11 tonne JetSelect trial took 17.91 kg to cross 146 m at 2.7 m/s, then 6.60 kg at 1 m/s under the revised pilot. A half turn in place fell from 68.91 kg to 3.02 kg. The pilot caps angular acceleration at 0.008 radians/s² and turn speed at 0.06 radians/s. Minimum-fuel allocation alone still cost 54.73 kg for the old turn. The Skiff must remain awake through the last degrees of alignment. Chaos sleeping at near-zero translation could discard angular momentum while the meter kept recording real commands. Confirm docking by pose and velocity as before. Never discount the meter or move a ship on the host to make the budget work.
