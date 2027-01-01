# How often should a working craft need fuel?

1 January 2027 · Review of the current fleet. One visit per day is a question to test. No tank, engine, work rate or service threshold changed for this review.

## Postal Skiff

[Post B issues the next parcel immediately](../../lib/loom/post.ex). The demonstration is an always-backlogged shuttle run. The [Skiff](../../lib/loom/skiff.ex) has a 200 kg tank, a 90 kg service threshold and a 10,800 kg dry mass. The last part of the fuel is for reaching Argosy. The pilot still has manoeuvring authority at zero.

In the longest available unaccelerated LiveUniverse watch on 1 January (08:53–14:21 UTC), eight pilots started 41 fills. We can pair 33 of those starts with the next one for the same pilot. **Every complete interval contained seven deliveries.** The median interval was 64.47 minutes, with a range of 54.84–73.77. This is elapsed time in a running watch, including brief pauses and reconnects. Continuously repeating that median interval implies about 22 visits per day.

| Observation | Count | Median |
| --- | ---: | ---: |
| Room in tank when connected | 41 | 139.58 kg |
| 146 m crossing between mail heads | 517 | 158.69 s |
| Loaded crossing | 269 | 6.653 kg |
| Empty crossing | 248 | 6.591 kg |

Run [the watch reader](../../scripts/skiff_intervals.py) on one unaccelerated Unreal log. It selects authoritative station changes and collapses duplicate grants. Compare arrival levels and time between fills. The cumulative engine counter occasionally moved backwards across samples, by up to 4.01 kg on one craft. These results use station events and fuel levels. Investigate the counter separately before using it as a billing source.

### Can a bigger tank buy a day?

The live Skiff uses 4,200 m/s effective exhaust velocity. The ideal cost of accelerating 11 tonnes to 1 m/s and braking back to rest is about 5.24 kg, even before torque, off-axis thrust and corrections. The observed 6.62 kg per crossing is plausible. Check the required accelerations before blaming the allocator.

For scale, infer equivalent delta-v per crossing as `4200 × ln(11000 / (11000 − 6.615))`. At the median crossing time, with about 20 minutes set aside for service travel, demand is roughly 1,370 m/s per day. Allow another 50 kg or so at today's mass for service manoeuvres. Use `(10800 + 90) × exp(delta_v / exhaust_velocity) − 10800` for an illustrative tank, retaining 90 kg at the end. This gives about **4.3 tonnes** at the current exhaust velocity, or around **275 kg** at the DT-01 main engine's 82,000 m/s. These are order-of-magnitude comparisons. Added tank structure, changes in engine thrust and power, payload, actual idle time and the longer pump stop all matter. The current Unreal pilot clamps fuel at 200 kg and rejects hull masses above 11,401 kg. A larger tank alone would invalidate that pilot.

First try genuine mail demand and let idle couriers stay at a rack. Seven deliveries per day would correspond to roughly one visit at today's route cost. If Loom needs continuous traffic, compare slower coasting and more efficient propulsion against the same manifest. Count parcels moved, working time, propellant per delivery and the time H02 is occupied. Leave the visit schedule to the pilot.

## DT-01

[The drone](../../lib/loom/rim_drone.ex) carries 110 kg and protects 40 kg for service. Dispatch checks the next duty too. A magnet pilot needs 64 kg to leave, and a truss pilot needs 70 kg or 74 kg depending on the bed. The crew waits for its least ready member.

| Task | Fuel per pilot, round trip | Earliest round trip near Bay 36 | Consecutive trips from full |
| --- | ---: | ---: | ---: |
| Magnet at Bay 36, including initial attachment | 16.29–16.33 kg | 13.27 h | About 3–4 |
| Trusses at Bays 42–47, six crews | 20.78–30.06 kg | 14.4–15.5 h | 2 before the first member needs service |
| H02 service from the magnet rack | 59.77 kg | 25.16 h | One pilot occupies the route |

Fuel comes from accelerated Unreal meter readings. Time is a lower bound from segment distances divided by the actual speed caps, with the shortest measured truss pickup included. No claim of a real-time day-long test. A different bearing changes the distance considerably. Bay 764 gives about 5.3 h for a magnet trip. Reusing a mounted carrier also avoids the first free approach.

The 40 kg reserve covered the observed 30.51 kg outbound service flight. The drone came back with 80.74 kg after a full fill, so a high-burn truss pilot might get only one additional job. **Keep the 110 kg baseline and compare local supply first.** A tanker could service eight attached pilots without eight separate trips. Compare net kilograms delivered to Old Town, crew hours available and round trips per day.

### Before adding more factories

Only the six truss crews and one magnet crew have persistent individual accounts. The older saddle carrier at Bay 36 still uses the commissioning speed profile. Its telemetry reported 145.81 kg on one engine by seating and 227.45 kg by return. This exceeds the tank even on the outbound leg. Treat that as a failed flight budget for 7D. Require a loaded and empty run within the reserve and give each crew a distinct ledger before counting it as operational. Increasing all drone tanks would hide this issue.
