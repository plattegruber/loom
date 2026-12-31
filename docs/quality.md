# Reviewing a rule in Loom

[Decisions](decisions.md) · [Domain model](domain-model.md) · [Skiff](../lib/loom/skiff.ex) · [Replay test](../test/skiff_replay_test.exs)

## Start with a question a character could answer

**Why did this Skiff turn away from B with the parcel still aboard?**

At 90.001 kg the pilot intends to deliver. At 90.000 kg it requests service. It knows its own tank reading, current order, cargo and any reservation Argosy granted. It has no access to the sender’s motive or the true contents of every tank in Loom. The same inputs should always explain the same action.

| Question | Example | Who owns the answer? |
| --- | --- | --- |
| What can it do? | Collect, carry, deliver, ask for fuel and use an assigned berth | Skiff and its components |
| What does it owe? | Deliver this particular parcel to B | Current delivery |
| What matters right now? | Its fuel has reached reserve | Skiff policy |
| What has it been promised? | H02 is reserved for this visit | Argosy |
| How does it get there? | Exit clear of the hull, turn, brake and align | Unreal pilot and JetSelect |
| What actually happened? | The current authority reported contact for this visit | Unreal and ActorSync |
| What changes permanently? | One connection, measured fuel transferred, one clearance | Loom watch |

[Skiff.next_action/1](../lib/loom/skiff.ex) derives the immediate action. [Propellant](../lib/loom/propellant.ex) collects fuel requests and Argosy assigns berths. The original mail obligation stays available through `Skiff.mail_action/1`. Recomputing an intention should never send a request or change a ledger. The service visit itself persists.

## Choose a representation by naming the mistake

| Mistake to prevent | Design rule |
| --- | --- |
| Negative delivery count generates a nonsense parcel number | A simple count may stay an integer. Specify its range, validate external input and test zero and out-of-range values. |
| Seconds interpreted as milliseconds, or an interval used as a deadline | Distinguish units and the purpose of time values at boundaries. Give instants and durations separate types when they interact. |
| A rack orientation passed in as a reserved berth | Distinguish preference, orientation and permission. A positive integer grants no rights. |
| A parcel identifier used as a visit identifier | Use distinct validated identifiers where these cross domain APIs. Encode strings in adapters. |
| Tank capacity added to a pump rate | Use quantities and explicit operations. Store a single canonical precision for a given dimension. |
| A departing vessel receives another docking grant | Model legal transitions. Require the current reservation and phase to advance. |
| A coordinate rejected because it is negative | Enforce the specific domain. Position can be signed, stock cannot. |

This is a direction for new and changed code. Existing numeric timestamps, raw IDs, string-keyed maintenance records and flight vectors still need attention. Prioritize boundaries where values can be confused. A type alias alone cannot reject a bad runtime value. Keep invalid inputs out through named constructors and decoders. Preserve a missing field's legacy default only when the old format actually omitted it.

## What choreography can decide

In the live Unreal source, `Source/Perijove/WatchFlight.inl` chooses clearance waypoints, checks alignment and waits for sustained rack contact. It can resume a visible transfer pose after reconnect. The new physics authority must establish contact again. [Flight.report/3](../lib/loom/flight.ex) checks the active grant, tag, timing and motion before settlement. Loom trusts Unreal to measure uninterrupted contact. It cannot reconstruct that interval from a single sample.

The pilot currently uses authored lanes. That gives us repeatable framing and clearance. A new camera angle should have no effect on the ledger. A different maneuver can change time and fuel consumption, which can legitimately change decisions. Replay comparisons must use the same accepted inputs.

## What fails the build today

Run `mix check`. GitHub runs it on each push and pull request before a release. It checks formatting, compilation and tests with warnings treated as errors. It rejects compile-connected dependency cycles. It runs the [decision layer checks](../scripts/check_domain.exs) against the compiled Skiff and value modules. The wider watch still has runtime dependency cycles. Run `mix xref graph --format cycles` to inspect them.

Run `mix check.domain` for the focused checks. Install a full Erlang/OTP distribution with Dialyzer. The first run builds a versioned lookup table under `_build/test`. No analysis tools ship with the production app. The checker examines direct imports and rejects unapproved dependencies, including the global watch, clock and renderer. It analyzes the same compiled modules with Dialyzer. This cannot prove every call safe or prevent dynamic dispatch. A new module belongs in the list when it joins this layer. Review the dependency before allowing it.

- [Generated scenarios](../test/fleet_properties_test.exs) vary available fuel by one gram around a reservation, permute the roster and compare a single transfer to two clock intervals. The seed in a failure identifies the exact case.

- [Skiff trip](../test/skiff_replay_test.exs) exercises both sides of the reserve threshold, waiting, a reservation, connection and clearance. It retries each physical report at settlement and restarts at all eight boundaries of one seven-event trip. The final world must be identical. The live fleet panel must display the measured amount while pumping, including with zero physics owners.
- [Value and custody checks](../test/domain_test.exs) cover exact mass, bounded transfer, replayed meters, historical saves and rack orientation. [Postal tests](../test/post_test.exs) exercise exclusive custody and stale reports.
- [Unreal replay](../test/recorded_flight_test.exs) takes recorded Skiff 01 contact evidence from the live adapter into an isolated watch. It injects a missing grant, an early delivery, a stale time, lost acknowledgement, restart and duplicates. This tests the decoded adapter boundary. The network protocol and flight physics still need an Unreal rehearsal.
- [Recovery tests](../test/quay_recovery_test.exs) exercise the authority boundary separately. A settlement test alone cannot establish that Unreal flew a valid approach.

## Before accepting a new behavior

1. Write a specific question, the actor’s available facts, and one fact it must never use.
2. Name the action, its reason, the owner allowed to grant it and the evidence needed to finish. Identify which commitments survive a restart.
3. Run the same decision on each side of the boundary. Test a refusal, a duplicate report and a restart during the most consequential transition. Give the test an explicit clock and any random draw.
4. Inspect every affected Mission Control state. An HTTP 200 for an idle ship says nothing about a panel shown only while pumping.
5. When the physical contract changes, rehearse loss of authority in Unreal. Record the build, scenario, measurements and result. Compare custody and fuel before judging the shot.
6. [Change one hidden fact](decisions.md#015--test-what-an-actor-can-know-and-decide) while holding the actor’s inputs constant. Check its choice before and after it can learn the change. In longer runs, identify the rule behind each required outcome.

## Next checks worth adding

- Extend the recorded pickup and delivery replay to a refuel with a second ship waiting. Keep durable outcomes separate from frame-by-frame physics.
- Expand the type checks to the adapter modules as they separate from the watch. Track runtime cycles independently from compile-time dependencies.
- Extend the berth generator to mixed vessel classes with different service restrictions. Keep each failing seed and reduce it to a small regression case.
