# Loom v0.0.1 · Argosy

Eight mail Skiffs call Argosy at once. Six get clearance. Follow **Skiff 07** in Mission Control to see its request, holding instruction and clearance when the first lane opens.

## Live flight mode

With LOOM_FLIGHT_KEY set, this same watch runs ActorSync for the eight Skiffs. Deploy one writer on the persistent volume. The first v2 startup saves the old flight store next to the ledger, recovers any old leases under the previous schema and migrates the cumulative propellant meters. Keep the key private. The Unreal launcher on the authorized workstation connects through Fly's private network. No public TCP listener is required.

The UE count is the number of active physics grants. A ship needs a matching docking or lane-clear report and a recent pose before a visit advances. An interrupted ship waits at its last checkpoint. Confirmed pumps can continue without a renderer. Forecast projects these transfers and assumes no future thrust or physical arrivals.

On Fleet, select an on-route ship and hold **Test · Set to 5 kg** until its rail fills to trigger a request. This shared sandbox control is available while Unreal is connected. It removes simulated fuel from the chosen ship only. The live gauge, tank and reservations stay in kilograms. New mail legs request a berth at or below 90 kg, favoring the last bay and its side when available. A latched request lasts through release. Even a dry Skiff can maneuver under the emergency rule.

Each Skiff carries 200 kg of combined liquid hydrogen and oxygen and has a dry mass of 10,800 kg. JetSelect reports actual mass flow at the configured effective exhaust speed of 4,200 m/s. The watch reads each ship's cumulative meter twice a second, accounts to the gram, and ignores repeats. Each connected pump transfers up to 2 kg per second until full. A dry tank pauses that berth. This first model treats propellant as one inventory with a fixed mixture and a fixed centre of mass.

### What is the courier carrying?

Select a hull under Fleet. [The post desk](lib/loom/post.ex) issues one [directive](lib/loom/directive.ex) per courier. It names the job, [parcel](lib/loom/payload.ex), pickup A and destination B. The sealed parcel has an ID and mass. No contents or sender motive travel with the directive. The first repeatable workload cycles through 96, 72 and 144 kg including the canister. A courier has one slot. Its flying mass equals hull plus actual fuel plus the parcel when aboard.

Each rack has a head for each of the eight hulls. **P** in Unreal looks down on A (amber) and B (blue). **1–8** follow a courier. Argosy only supplies fuel. A fuel stop interrupts the current leg and preserves the order, parcel and receipt count. Physical proof at the correct rack plus the matching active visit transfers custody in one saved watch update. The transfer animation can restart after loss of a grant. The desk never advances by elapsed time alone.

A owns waiting parcels. Pickup moves one onto the courier. B accepts it once, retains its most recent parcel per lane and increments the cumulative receipt count. Older receipts roll off as B empties its trays. A dispatches the next order only after delivery. [Recovery and refusal tests](test/post_test.exs) exercise both ends. Pre-postal snapshots retain fuel, queue and flight records and start with one waiting job per courier.

Use the matching postal Unreal build. In the existing ActorSync v2 visit field, after the original nine values the host publishes serial, loaded flag, home berth, parcel kg, dry kg, parcel ID, directive ID and active stop. The client replies with the four visit identity fields plus serial, loaded flag and home berth. Pickup and delivery are reported as collected and delivered. A stale visit cannot confirm a newer parcel.

Without LOOM_FLIGHT_KEY the original timer demonstration below is still available. Its fixed route burns and one-shot transfers are isolated from live flight.

## Run locally

Tested with Elixir 1.18.4 and Erlang/OTP 27.3.4.6. Clone this repository, enter its root and run the following commands. Allow Mix to install Hex and Rebar if prompted.

```sh
mix deps.get
mix check
iex -S mix
```

In Windows PowerShell use `iex.bat -S mix` for the last command. PowerShell reserves `iex` for a different command.

Open [Mission Control](http://localhost:4000). The watch runs independently of every browser.

- **Watch** at `/watch` is a second screen beside Unreal. It leads with the next thing worth seeing and the key that frames it. A countdown is a known deadline and a distance is a measurement. Loom never turns one into the other. Press a moment, or a Skiff in the picture, to stay with it. Press it again to let go. **Held up** names who is waiting and why. With flight held, the page says when it stopped, what comes first when it resumes and what carries on without it.
- **Quay** shows the current tank reading, fuel promised, berth assignments and queue. Select a still or use the arrow keys while the viewer has focus. The expand button opens the selected field guide image. Hold **Refill** until its rail fills. A tap does nothing.
- **Live view** opens first in the observation deck when the 3D model of Argosy is present. Its spheres share the pooled gauge. Its hangars, array and intake read the same watch as the panels below. A hangar shows a level only once Unreal has metered fuel into the craft. Without the model the deck shows its stills.
- **Refill** beside Propellant lets any visitor fill Argosy to 60,000 kg for the shared watch. The watch settles due transfers, records one refinery batch on the radio and clears waiting ships in order. The button reads **Full** until fuel moves out of the tank. This is a temporary supply control until the refinery runs on its own.
- **Fleet** follows one Skiff through its mail run. Select any occupied hangar, queued ship or radio sender to inspect a vessel. A direct link such as [Skiff 07](http://localhost:4000/fleet/7) opens its channel. When the 3D models are present, the ship shows its fuel level on its own tank and carries its parcel only while it is on board.
- **Radio traffic** can be filtered or paused independently in each browser. Enable the speaker for a short burst of static on new transmissions. Audio starts off.
- **Forecast** projects three minutes of the current shift with no further supply. Scrub to inspect all eight vessels, available fuel and upcoming departures. Recalculate to start from a fresh observation. The radio continues to report live events.

Images are stills from the [Loom field guide](https://loom.voyage/wiki/). Telemetry comes from the Elixir watch. No Unreal runtime or external asset service is required. The local Inter and IBM Plex Mono font licenses are in `priv/static/art`.

### The 3D models

Keep the models out of Git. Put them in a `models` folder beside the snapshot: `data/models` locally, `/data/models` on the production volume. Mission Control serves only the files below, so anyone who can open Mission Control can download them. A page shows its stills until all of its files are there.

| File | Page | Prepare it in [loom-ui](https://github.com/plattegruber/loom-ui) |
| --- | --- | --- |
| `argosy.glb` | Watch, Quay, Map | `npm run model` with `tools/argosy.json` |
| `skiff-fleet.glb` | Watch, Fleet, Map | `npm run model` with `--without "Skiff pennant"`, because one model stands for all eight hulls |
| `dispatch-pod.glb` | Fleet | `npm run model` |

The files in `priv/static/ui` are the built output of that library.

### The look

Watch, the Quay, Fleet and Map use the [loom-ui](https://github.com/plattegruber/loom-ui) components. Their page rules are in `priv/static/look.css`. The other pages still use `priv/static/mission.css`. To update the components, run `npm run build` in loom-ui and copy its `dist` scripts, `loom-ui.css`, font and license files into `priv/static/ui`.

Use `mix run --no-halt` for a server without an interactive shell. Set `LOOM_HEADLESS=1` to disable HTTP entirely. Set `PORT` to change the local port. The HTTP listener accepts loopback connections only.

## Production on Fly

The [Fly configuration](fly.toml) runs one always-on Machine in Ashburn with one volume at `/data`. Keep the count at one. Each watch owns its snapshot exclusively. A deploy briefly interrupts viewers while the replacement process reloads the shift and catches up. A host failure requires recovery from a backup if the volume is lost.

The production release uses `PHX_HOST=control.loom.voyage`, a stable Fly secret named `SECRET_KEY_BASE`, and `LOOM_SNAPSHOT=/data/argosy.json`. Fly terminates HTTPS. LiveView accepts the public HTTPS origin. The container refuses to boot without its volume. An empty volume starts a new shift by default.

To move an existing shift, stop its writer and stage the base64-encoded snapshot as the Fly secret `LOOM_INITIAL_SNAPSHOT` before the first deploy. The entrypoint imports it only when the volume has no snapshot. Check the departure count and tank reading, then remove the launch secret. Keep a separate backup.

The [workflow](.github/workflows/check.yml) tests every change. On main it also builds the release container and checks the dashboard and snapshot across a restart. To enable deployment, configure the app and certificate, then set the GitHub Actions secret `LOOM_CONTROL_FLY_TOKEN` to a deploy token scoped to this app. Push to main or run **Loom checks** on main to deploy the tested image. Replace the token before expiry. Keep signing secrets and snapshots out of Git.

After a deploy, check `/healthz` for a responsive watch, then open the console and verify the clock advances. For a code rollback, revert the change on main after checking snapshot compatibility. Restoring data is a separate operation.

## What to look for

On a fresh start, the gauge reads 48,000 kg out of 60,000 kg. The watch promises 390 kg to the first six Skiffs, in arrival order with ties broken by hull number. At 11 seconds Skiff 01 docks. At 31 seconds the watch records a transfer of 40 kg. Skiff 07 still has to wait until the departing ship clears Hangar 1 at 41 seconds.

The simulation advances one second per real second. The short mail runs, burn quantities, approach times and 2 kg/s pumping rate are scenario assumptions. Transfers settle in one operation at the end of fueling. The watch keeps the last 60 radio messages. Radio is immediate and reliable in this version.

Each Skiff burns fuel on its mail run and returns. When the tank cannot cover the next request, the queue waits for supply. Hold **Refill** on the Quay or record a partial delivery in the running IEx session with a new sequential number and a mass that fits in the tank.

```elixir
shift = Loom.Watch.read()
shift.tank
Loom.Watch.receive_batch(shift.batch + 1, 10_000)
```

Reusing that same number returns `{:error, :unexpected_batch}`. If a reply is lost, check the committed batch number before making another delivery.

## Persistence and isolated runs

The watch writes versioned JSON to `data/argosy.json` after each change. Its supervisor restarts the watch after a crash. A fresh application process loads the same file and processes missed deadlines, including time while the application was stopped. There is no automatic history reset or fuel refill.

Run one application per snapshot. This local file has one writer and no cross-process lock. Set `LOOM_SNAPSHOT` to a new file for another shift. Back up the file with the application stopped. Only use snapshots you trust.

To simulate an hour instantly without touching the live shift, evaluate this in IEx.

```elixir
shift = Loom.Universe.new(0) |> Loom.Timetable.advance(3_600)
{shift.argosy.departures, Loom.Mass.to_kg(shift.argosy.delivered), Loom.Tank.stock_kg(shift.argosy.tank)}
```

## Reading the code

1. [Argosy](lib/loom/argosy.ex) applies due events and records the radio exchange.
2. [BerthRegister](lib/loom/berth_register.ex) decides who can approach. [Tank](lib/loom/tank.ex) transfers fuel.
3. [Watch](lib/loom/watch.ex) serializes changes and confirms them on disk through [Snapshot](lib/loom/snapshot.ex).
4. [MissionLive](lib/loom_web/mission_live.ex) reads the watch once a second. All world rules run without Phoenix or Unreal.

Run `mix check` before committing. It verifies formatting, compiles with warnings treated as errors and runs the ExUnit suite. Tests use their own clocks and files.

## Local flight chart

Open `/map/1` or select View route on a courier. Orbit, Top, Post and Follow share one local XYZ frame in metres. Drag or use arrow keys to rotate. Zoom with the wheel, buttons or +/−. Home restores the overview. Hull numbers select a vessel without issuing it commands. Argosy and the Skiffs are drawn from the same model files as the Quay and Fleet. Without those files, or until they load, plain shapes stand in.

ActorSync supplies the eight poses. The renderer draws lightweight schematic hulls and enlarged markers for legibility. Post and berth coordinates use the contact rules. Amber dashes show intended stops and approximate lane corners. They do not instruct the pilot. Mint shows sampled motion. Only the last five minutes are retained in memory. Restarting Loom clears the trails. Losing flight authority leaves the last position and breaks the trail. No fallback flight runs in the browser.

## Actor journal

The host appends one JSON object per line to `<LOOM_SNAPSHOT>.actors.jsonl` when something happens. On Fly this is `/data/argosy.json.actors.jsonl`. Rotation keeps the current file and one older `.1` at about 8 MiB each. Checkpoints remain authoritative. If logging fails the watch continues and warns at most once a minute. A crash between checkpoint and append may leave a gap.

From the running release's private console, run `Loom.ActorLog.tail("tanker-1", 30)`. This includes messages and transfers from other actors involving Keel. Use `tanker-2` for Fork, `argosy` for the station, `dt-8171` for that pilot, `skiff-01` for a courier or `r8-front-a` for installation receipts. The read limit is 1 to 500 records. To read the same files locally in PowerShell, use

```powershell
$log = "data/argosy.json.actors.jsonl"
Get-Content "$log.1",$log -ErrorAction SilentlyContinue |
  ConvertFrom-Json |
  Where-Object { $_.actor_id -eq "tanker-1" -or $_.peer_id -eq "tanker-1" } |
  Select-Object -Last 30
```

`at` is the watch time in Unix seconds, or the reported finish time for a transmission or installation. `recorded_at` is UTC at append. Filter radio by net and sequence, service by ticket and pilot, and H01 by tanker and cycle. A transfer lists the supplier first. Sum `amount_g` once per transfer. On H01, `pilot_g` and `cargo_g` are its two parts. The journal covers skiff activities, relief decisions, radio calls, worker duties, tanker legs, tanker and drone transfers, stern visits, ice processing and ring receipts. It omits continuous flight telemetry.
