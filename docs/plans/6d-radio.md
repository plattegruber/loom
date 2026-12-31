# 6D.1 · Argosy service radio

[Open the receiver](https://control.loom.voyage/radio) · [Radio](../../lib/loom/radio.ex) · [Fuel conversation](../../lib/loom/quay_radio.ex) · [Tests](../../test/radio_test.exs)

Open **Five-call drill** for a local exercise. It uses the flight watch’s decision and service rules on a separate copy of five couriers. It ends at approach authorization. Live traffic in the sidebar continues independently. Choose Skiff 05 and the tower frequency to see the other four grants arrive first. Select **Return to live** when finished.

## On air

The installed service set monitors two channels. Pilots call and read back on **126.500 MHz VHF**. Argosy replies on **402.250 MHz UHF**. The watch measures speech in whole seconds, allowing 2.5 words per second and at least two seconds. The text represents speech. No sound or synthesized voice is required.

Independent transmitters can overlap. Argosy can receive several clear calls while talking. Its single controller speaks one reply at a time. Ties resolve by Skiff identity. This is an intentionally reliable simulation. No deliberate loss, noise, signal degradation or interference is modeled.

Transmission range is 10 km in the local Unreal quay frame. Argosy’s antenna is at the centre of the six seats. The watch retains the connectivity between stations. It does not copy every position into the radio record. An isolated rehearsal without flight positions assumes a local network. Audience membership is sampled when a sentence is scheduled. A service exchange that has already started retains its link to its intended peer.

The receiver shows recorded traffic and currently airing words. Selecting a carrier filters the station’s dual-watch record. Reception does not change the destination or grant authority. An overheard clearance gives the listener no right to move.

## Five simultaneous requests

| Elapsed time | What happens |
| --- | --- |
| 0–3 s | Five pilots request service. The desk has no completed request yet. |
| 3 s | Argosy receives the requests together. A granted lane and its fuel are held immediately. |
| 3–7 s | The controller gives Skiff 01 its clearance. Four replies remain queued. |
| 7–9 s | Skiff 01 reads back the lane as Argosy speaks to Skiff 02. |
| 9, 13, 17, 21, 25 s | Each completed readback permits one pilot to begin its approach. |

When a lane or stock is unavailable, Argosy queues a standby reply and retains the request. The next eligible allocation queues a clearance. Unreal sees the existing waiting phase and no assigned lane until readback. Physical contacts, fuel accounting and lane clearance still require their existing evidence. A communications timer cannot dock a vessel.

## Evidence and boundaries

The R01 local Unreal rehearsal connected 12 flight actors. Five Skiffs reached reserve in the same second. The watch recorded five requests, five clearances and five readbacks. Unreal received H01 through H05 in turn. Skiff 01 docked at 0.001 m/s and the pump started. The rehearsal ended there.

The automated drill checks reloading at each second, exact tuning, a range boundary, passive reception, standby and the last word before motion. A v1 save without an air record restores with idle radios. Existing visits continue under their original terms. The simulation keeps up to 60 completed transmissions plus pending traffic.

This first conversation covers live Skiff refueling. Maintenance, Dredger, postal receipt and refinery notices remain operations log entries. Radar and other conversations are future work.
