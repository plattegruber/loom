# Argosy tanker | How quickly can a crew get back to work?

**1 January 2027 · Engineering trial.** [Argosy owns the tanker](../decisions.md#028--argosy-owns-the-dt-01-tanker). Give its pilot a holding point at Old Town and recall it to reload. Keep the existing H02 direct route. Survey H01 first for the tanker. The live display still quotes a 2,000 kg delivery hold. No tanker is flying or transferring fuel in the live universe.

## What changes the design

The [original four-crew watch](7c-tender.md) needed 1,632.689 kg. At 1,664 kg per 14 hours across the seven crews, that particular delivery buys **13 h 44 min** of supply. Dividing the tanker's nominal capacity by aggregate demand would give 16 h 50 min. The 367.311 kg still aboard at return explains the difference.

For the next physical trial choose **3,500 kg deliverable plus a separate 1,000 kg flight tank**, with a 2,000 kg load comparison. Seven crews at two budgeted duties each need 3,328 kg. Every fill must be limited to measured space. Centralize cargo around the mass center. A pair of opposed primary drives is worth a fit study. The reference configuration spent 883.852 kg on the seven-stop flight. Adding a numerical reverse main and 500 kg of equipment brought that to 666.289 kg. Keep the drive facing the factory cold near structures and use maneuvering jets for close work. Plume clearance, heat and power remain open.

## One trip

The standalone JetSelect trial used the existing 21-jet Tender table as a numerical reference, a 43 t dry mass, and the DT-01 8171 approach as a distance proxy. No hull was added. The reverse-main variant mirrors the 249.4 kN axial engine with 82 km/s effective exhaust velocity. Attitude stays fixed. Allocation uses achieved thrust and updated mass every 50 ms or less during burns, with analytic coasts and a stop at each waypoint. The 52 extended runs passed 482,928 allocations. This verifies the simplified motion budget. It does not exercise closed-loop docking.

Keep the slow terminal legs. On the 105.21 km and 33.42 km open legs try 12 and 8 m/s, with 0.2 m/s² ramps. Braking alone requires 360 m and 160 m respectively. The straight segments are unverified for clearance. A separate tanker pilot needs its own speed and resume bounds. The DT-01 relief checkpoint rejects speeds above 8 m/s.

| Loop via the magnet rack | Open caps | In motion | Total at 2 kg/s | Total with 40 kg/s loading |
| --- | --- | ---: | ---: | ---: |
| 2 t aboard, four crews, 32 connections | 9.5 / 7 m/s | 13.13 h | 14.58 h | 14.30 h |
| Same four crews | 12 / 8 m/s | 11.53 h | **12.99 h** | 12.69 h |
| 3.5 t aboard, seven crews, 56 connections | 12 / 8 m/s | 11.71 h | **14.19 h** | 13.66 h |

The four-stop loop goes from the 8171 waypoint to beds 14, 16, 15 and 17 and back, 2,722 m locally. The seven-stop loop takes beds 18, 16, 14, 17, 15, 13 and the magnet, 3,356 m locally. Local motion uses 1 m/s. Both columns include one cargo reload of the quantity delivered, a separate refill for flight burn, 2 kg/s distribution with each individual pump time rounded up, 58 s per coupling including Argosy, 180 s per bed, 9 s per call and 626.2 s of queue delay. Coupling and alignment are assumptions. The call time came from two uncontested drone calls. The queue sensitivity uses the 95th percentile residual wait from Skiff occupancy at H01 in one 5 h 28 min watch, with five complete visits. It cannot predict mixed traffic.

Argosy's existing Welder receives 40 kg/s. That rate requires a compatible tanker coupling. Survey the H01 lane, wrist sweep, hold and escape path in Unreal. The H02 drone check sweeps just 4.7 m by 4.1 m along the final approach. Those dimensions describe tested clearance, not the door width. A radio request can join a queue far out. Delay the exclusive approach grant until a safe nearby hold. Keeping H02 assigned from the existing drone readback can occupy it for over 93 minutes even before pumping.

## A month of calls

Run `MIX_ENV=test mix run --no-start scripts/tender_cycles.exs` from the repo. [The script](../../scripts/tender_cycles.exs) has no watch connection. It exercises all 56 pilots through duty dispatch, cumulative burn and full-fill quotes. The oldest waiting request goes first. Refill only the missing cargo and account for each gram. The queue trial budgets time for an entire 1,000 kg pilot refill each cycle. It assumes adequate station stock. This timing sensitivity is separate from the per-route JetSelect burn test.

| Waiting and recall rule | Hold | Departures from Argosy | Crew time available | 95th percentile wait |
| --- | ---: | ---: | ---: | ---: |
| Wait loaded at Argosy, return when queue empties | 2 t | 38 | 82.57% | 16.22 h |
| Wait at Old Town until less than a full crew refill remains | 2 t | 32 | 85.52% | 12.43 h |
| Same rule at Old Town | 3.5 t | 16 | 85.96% | 12.65 h |
| Also reload after serving every crew once, when nobody is waiting | 3.5 t | 18 | **90.15%** | **12.37 h** |

These are the staggered near-ring cases at 12/8 with a busy lane. The last policy still loses almost a tenth of potential crew time. A missed tanker can cost a crew most of a shift. The most useful next measurement is the time from the first fuel refusal to the next loaded departure. Check that the tanker can recouple without blocking the outgoing load. Do not assume continuous construction from aggregate fuel throughput.

The 384 cases cross two burn profiles, two starts, three dispatch rules, two capacities, four transit times and four handling assumptions. Crews start full, together or offset over a duty. Near-ring trials repeat Fuel02 to Fuel03 meter changes with 14.4 h truss and 13.27 h magnet duties. For 8111 and 8171 which also took H02 service, shoe 3 on the same carrier supplies a proxy. Budget trials use the full allowance every 14 h. The busy case adds 908 s per reload, a rounded Skiff-only H02 residual, with 2 kg/s pumps. Slow handling adds 5,732 s of queue time, 120 s per drone and 0.5 m/s local motion. The Welder variant uses 627 s and 40 kg/s loading. The idle recall floor is 560 kg, eight tanks at their 40 kg reserve.

Availability counts all time after each crew starts except waiting for and receiving service, including unfinished waits at day 28. Percentiles cover completed calls. All pilots have work available whenever fueled. The trial omits traffic conflicts, moving destinations, H02 diversion, interlocks and docking failures. The test cannot establish day-to-day availability. Repeat it with real clearance and pump receipts before commissioning the ship.
