# 7B · The return to Argosy

## Early calibration

[JetSelect readings](../../test/fixtures/ashgrove_truss.csv) cover one truss flight from Old Town. Each shoe column is cumulative grams. Engagement repeats one free drone’s maneuver eight times. Under lock each main nozzle supplies its own mass flow. Independent rounding can account for four grams across the team.

| Burn | Installed | Back at Old Town |
| --- | ---: | ---: |
| Team | 371.638 kg | 446.617 kg |
| Shoes 1–4, each | 46.460 kg | 55.831 kg |
| Shoes 5–8, each | 46.449 kg | 55.823 kg |

The first faster trial used 3,793.940 kg against 880 kg on board. The new trial also changed departure geometry. Caps were 40 m/s in the bore, 11 m/s across the rim and 3 m/s on short legs. Exhaust velocity remains 82 km/s. The slower profile is confined to one local truss. Production still uses commissioning speeds.

Each DT-01 has 4,390 kg dry mass and 110 kg capacity. Duty numbers guard the meter against repeated messages. Preserve 40 kg when considering the next lift. A job too expensive even on a full tank needs replanning. Argosy can hear Old Town throughout Loom. Pilots call from the holding point as a traffic rule. H02 shares one queue with other traffic. Hold a full tank ceiling during approach.

[Tests](../../test/rim_drone_test.exs) cover the burn record, mixed fuel levels, a busy berth, reliable radio and recovery.

## Commissioned crew

The truss frame at 7A has eight persistent operators, DT-01 8111 through 8118. Other factories still use the commissioning timetable. The full crew shares one ActorSync grant. Each member has its own fuel ledger. The next truss is held while any member is away. Other crews keep working.

The initial stock assumption is 83 to 104 kg across eight tanks. The first mission inherited from a build with only a group meter closes on its existing timetable. Those eight individual gauges open at home at 60 to 109 kg. Later missions carry actual readings forward. The earlier direct loaded and empty trip at 16, 4 and 1.8 m/s used 208.874 kg in total. The new bed 18 duty includes the factory pickup. The initial trial topped out at 43.733 kg per member. With 9.5, 2.4 and 1.05 m/s caps on the bore, rim and short legs the repeated trip to pitch 36 measured 197.439 kg total, 21.769 to 27.602 kg per member. This is one route, so review other bearings before expansion. Plan for 30 kg apiece plus a 40 kg bunkering reserve. Only a home receipt can release an operator.

1. Unreal reports cumulative grams for each locked engine. Loom chooses one eligible member at a time for the return corridor.
2. The operator unlocks and backs four metres clear. FlightWeave guides each leg of the surveyed route. JetSelect's achieved thrust on the sixteen maneuvering jets pays for each turn, burn and stop. The big bell stays offline. There is no general traffic avoidance on this route.
3. At the Argosy holding point the pilot calls the quay, waits for H02, and reads back clearance. Skiffs share that berth. The 2 kg/s pump requires a fully open door, a stopped craft under 2 mm/s, a position within 12 mm per axis and less than 12 mm between arm tip and service face.
4. Loom dispenses from Argosy's actual stock up to 110 kg. A confirmed physical connection continues pumping across downtime. Flight requires Unreal authority. Hold H02 while the arm retracts and until the craft clears the approach at 100 m forward and 61 m up.
5. Home means the same shoe, within 30 mm on each axis at less than 2 mm/s, after seating and locking. The next low member may then depart. The last return releases the crew for another lift.

The order suffix V carries pitch, member, state and fuel allowance in grams. M in progress carries the eight cumulative meters or the single migration marker. R carries the active member, segment, cumulative burn, physical evidence and pilot checkpoint. Ignore old readings and mismatched identities. The watch retains stock and the pump clock. The foreman retains the open assignment. See [return tests](../../test/rim_visit_test.exs).

## Six active crews

[Six-bed survey](7a-ashgrove.md#six-crews-at-7a) · [Readiness and routes](../../lib/loom/truss_beds.ex) · [Duty-accounting tests](../../test/truss_traffic_test.exs).

The longest individual duty on bed 14 used 30.095 kg during the restart rehearsal. Allow 34 kg there for the extra stops. The other five beds retain 30 kg. Every crew protects 40 kg for service. A flight occupies its own berth approach, and only one member can use the H02 corridor at a time. Ready crews may complete their own meter reconciliation and leave while the H02 pilot is away.

An accelerated disposable trial gave 8161 a starting 83 kg and the other drones 110 kg. After unloading, 8161 visited H02. With a full tank, the original 6.1 and 3.35 m/s long legs cost 40.213 kg on the return. The member docked correctly but missed the next offer by 213 g. Replaying that pump checkpoint at 4.25 and 2.35 m/s produced 80.245 kg at the same mount. The foreman offered bed 13 truss 12. All 48 records, nine installed trusses and six second assignments survived a cold ledger read. This is a check of one visiting member, not a guarantee for every mount and orientation.

## Two active crews

The [dual-bed watch](7a-ashgrove.md#two-crews-at-7a) retains one shared H02 service path. Each home stop has an independent duty number and eight meters. A second crew can continue an assigned flight during a visit. If both are home, the active visit keeps the berth and approach path. A member must return to its assigned bed and mount. The first two measured round trips used 200.772 and 200.645 kg, with a maximum individual burn of 28.625 kg against the 30 kg estimate. These figures describe one pair of pitches.

## Operational cost

An accelerated local run stopped the host and Unreal during a transfer. The pilot restored at H02, reached 110 kg and returned with 72.677 kg. At live speeds the journey takes hours each way. A serialized corridor can dominate truss throughput. Measure the queue before extending the same arrangement to other factories.

## 7B endurance, 1 January 2027

The isolated Unreal watch continued a saved shift with 48 truss drones and eight couriers. The six crews installed twelve numbered trusses across two rotations. DT-01 8161 had already completed one service trip. After restart 8111, 8112 and 8113 returned to bed 18 with 81.010, 79.515 and 81.003 kg respectively. The last sample showed 8114 leaving for its own turn. ActorSync reported zero rejected samples. No courier requested H02 during this accelerated interval. The separate [berth test](../../test/rim_drone_test.exs) puts a Skiff in H02 before the drone calls.

The review exposed stale readings on low crews waiting for another crew to finish. The watch now debits all eight meters on the home stop. The waiting crew takes the route later using its recorded duty. A duplicate report cannot charge again.

The [controller endurance test](../../test/truss_endurance_test.exs) drives three waves through six beds, reloads the ledger at each wave and checks every crew can accept its next order. It uses a uniform 25 kg duty and a fixed 60.535 kg service trip, with pump and radio running on the test clock. The test covers 122 service visits and balances total fuel against Argosy’s inventory and the drone meters. Only the first four visits above were observed in Unreal. The rehearsal accelerated pilot integration and left the radio and pump on wall time. It establishes neither real-time throughput nor uninterrupted day-long service.
