defmodule Loom.RefineryTest do
  use ExUnit.Case, async: true
  alias Loom.{Argosy, Flight, Forecast, Propellant, Refinery, Snapshot, Watch}
  @moduletag :tmp_dir
  @day 86400

  defp ice(id, at, kg \\ 100_000) do
    %{
      "id" => id,
      "visit" => "visit-" <> id,
      "mass_kg" => kg,
      "variant" => "SplitKeel",
      "accepted_at" => at,
      "state" => "raw",
      "recoverable" => 0.6
    }
  end

  defp yard(lots, kg \\ 48000) do
    w = Loom.Universe.new(0)

    ships =
      Enum.map(
        w.skiffs,
        &Loom.Skiff.with_fuel(%{&1 | activity: %Loom.MailRun{}}, Loom.Mass.kg(200))
      )

    %{
      w
      | argosy: %{w.argosy | raw_ice: Map.new(lots, &{&1["id"], &1}), tank: Loom.Tank.new(kg)},
        skiffs: ships
    }
    |> Argosy.assign_hangars()
  end

  test "a 6A receipt is booked once from arrival and survives an outage across completion", %{
    tmp_dir: dir
  } do
    path = Path.join(dir, "w")
    now = :atomics.new(1, signed: true)
    opts = [path: path, clock: fn -> :atomics.get(now, 1) end, automatic: false, physical: true]
    Snapshot.save!(path, yard([ice("A", 1)]))
    :atomics.put(now, 1, 3 * @day)
    pid = start_supervised!({Watch, opts})
    w = Watch.read(pid)

    assert %{
             "state" => "refining",
             "start_at" => 1,
             "finish_at" => 259_201,
             "pending_g" => 0,
             "credited_g" => 0
           } = w.argosy.raw_ice["A"]

    assert Loom.Tank.stock_kg(w.argosy.tank) == 48000
    stop_supervised!(Watch)
    :atomics.put(now, 1, 4 * @day)
    restarted = start_supervised!({Watch, opts})
    after_outage = Watch.read(restarted)
    assert after_outage.argosy.gauge.fuel_kg == 60000
    assert after_outage.argosy.batch == 1

    assert %{
             "state" => "pending",
             "recoverable_g" => 60_000_000,
             "residue_g" => 55_000_000,
             "yield_g" => 45_000_000,
             "pending_g" => 33_000_000,
             "credited_g" => 12_000_000,
             "last_portion" => %{"id" => "A/12000000"}
           } = after_outage.argosy.raw_ice["A"]

    stop_supervised!(Watch)
    back = start_supervised!({Watch, opts})
    assert {:error, :unexpected_batch} = Watch.receive_batch(back, 1, :to_capacity)
    Watch.tick(back)
    assert Watch.read(back) == after_outage
  end

  test "a real pump frees gram-accurate headroom and two lots settle oldest first" do
    w = yard([ice("A", 0), ice("B", 1000)], 14999.999) |> Refinery.book()
    w = Flight.advance(w, 3 * @day)
    assert w.argosy.raw_ice["A"]["state"] == "settled"
    assert w.argosy.raw_ice["B"]["state"] == "refining"
    assert w.argosy.raw_ice["B"]["start_at"] == 1
    assert w.argosy.raw_ice["B"]["finish_at"] == 3 * @day + 1
    w = Flight.advance(w, 6 * @day)
    assert Loom.Tank.stock_kg(w.argosy.tank) == 60000
    assert w.argosy.raw_ice["B"]["credited_g"] == 1

    ship =
      Loom.Skiff.with_fuel(
        %{
          hd(w.skiffs)
          | activity:
              Loom.Refueling.request(0)
              |> Loom.Refueling.reserve(1)
              |> Loom.Refueling.connect(6 * @day)
        },
        Loom.Mass.kg(90.123)
      )

    w = w |> Loom.Universe.replace(ship) |> Flight.advance(6 * @day + 60)
    assert Loom.Mass.to_kg(w.argosy.delivered) == 109.877
    assert w.argosy.batch == 3
    assert Loom.Tank.stock_kg(w.argosy.tank) == 60000
    assert w.argosy.raw_ice["B"]["last_portion"]["id"] == "B/109878"
    assert Flight.advance(w, 6 * @day + 60) == w

    for lot <- Refinery.lots(w) do
      assert lot["input_g"] == lot["residue_g"] + lot["credited_g"] + lot["pending_g"]
    end

    assert 14_999_999 + 90_000_000 ==
             Propellant.grams(Loom.Tank.stock_kg(w.argosy.tank)) +
               Propellant.grams(Loom.Mass.to_kg(w.argosy.delivered)) +
               w.argosy.raw_ice["B"]["pending_g"]
  end

  test "24 lines fill before queueing and shorter lots release their line first" do
    rows = for n <- 1..25, do: ice(to_string(n), n * 1000, if(n == 9, do: 50_000, else: 100_000))
    w = yard(rows, 0) |> Refinery.book()
    assert w.argosy.raw_ice["25"]["line"] == 9
    assert w.argosy.raw_ice["25"]["start_at"] == w.argosy.raw_ice["9"]["finish_at"]
    active = Flight.advance(w, 100)
    assert length(Refinery.running(Refinery.lots(active))) == 24
    assert active.argosy.raw_ice["25"]["state"] == "queued"
    assert Refinery.book(active) == active
    assert Flight.advance(active, 3 * @day + 1).argosy.raw_ice["9"]["last_portion"]["batch"] == 1
  end

  test "the live bank retains old fuel and work across upgrades and never restocks on restart", %{
    tmp_dir: dir
  } do
    path = Path.join(dir, "upgrade")
    w = yard([ice("A", 0)], 5000.123) |> Refinery.book() |> Flight.advance(10)
    Snapshot.save!(path, update_in(w.argosy.raw_ice["A"], &Map.delete(&1, "line")))
    opts = [path: path, automatic: false, physical: true, clock: fn -> 42 end, tank_bank: true]
    pid = start_supervised!({Watch, opts})
    first = Watch.read(pid)
    assert Loom.Tank.capacity_kg(first.argosy.tank) == 600_000
    assert first.argosy.gauge.fuel_kg == Loom.Tank.stock_kg(first.argosy.tank)
    assert Loom.Tank.stock_kg(first.argosy.tank) == 545_000.123
    assert first.argosy.raw_ice == w.argosy.raw_ice
    assert first.argosy.batch == 0
    stop_supervised!(Watch)
    second = start_supervised!({Watch, opts})
    assert Watch.read(second) == first
  end

  test "a release clears a waiting pilot without inventing a flight or docking" do
    w = yard([ice("A", 0)], 0) |> Refinery.book()

    w =
      Loom.Universe.replace(
        w,
        Loom.Skiff.with_fuel(
          %{hd(w.skiffs) | activity: Loom.Refueling.request(10)},
          Loom.Mass.kg(10)
        )
      )

    before = Flight.advance(w, 3 * @day - 1)
    assert hd(before.skiffs).activity.phase == :waiting
    after_release = Flight.advance(before, 3 * @day)

    assert %{phase: :approaching, due_at: nil, hangar_id: 1} =
             Loom.BerthRegister.customer(hd(after_release.skiffs))

    assert Loom.Tank.stock_kg(after_release.argosy.tank) == 45000
    assert hd(Flight.advance(after_release, 7 * @day).skiffs).activity.phase == :approaching
  end

  test "older pending output takes priority over later lots even after a long outage" do
    w = yard([ice("B", 0), ice("A", 0)], 60000) |> Refinery.book() |> Flight.advance(8 * @day)
    assert Enum.all?(Refinery.lots(w), &(&1["state"] == "pending"))
    assert w.argosy.batch == 0
    assert w.argosy.raw_ice["A"]["start_at"] == 0
    w = Flight.advance(put_in(w.argosy.tank, Loom.Tank.new(9000)), 9 * @day)
    assert w.argosy.raw_ice["A"]["credited_g"] == 45_000_000
    assert w.argosy.raw_ice["B"]["credited_g"] == 6_000_000
    assert w.argosy.raw_ice["A"]["last_portion"]["batch"] == 1
    assert w.argosy.raw_ice["B"]["last_portion"]["batch"] == 2
  end

  test "two Dredger receipts survive a restart, a full tank and a later pump", %{tmp_dir: dir} do
    path = Path.join(dir, "quay")
    t = :atomics.new(1, signed: true)
    opts = [path: path, clock: fn -> :atomics.get(t, 1) end, physical: true, automatic: false]

    service = %{
      "step" => "waiting",
      "remaining" => 12_000_000,
      "requested" => 1,
      "pump_at" => nil
    }

    w = yard([ice("X", 0), ice("Y", 1000)], 0)
    Snapshot.save!(path, put_in(w.argosy.stern, %{"service" => service}))
    :atomics.put(t, 1, 3 * @day - 1)
    first = start_supervised!({Watch, opts})
    assert Loom.Service.get(Watch.read(first))["step"] == "waiting"
    stop_supervised!(Watch)
    :atomics.put(t, 1, 7 * @day)
    next = start_supervised!({Watch, opts})
    w = Watch.read(next)
    assert Loom.Service.get(w)["step"] == "outside"
    assert w.argosy.raw_ice["Y"]["pending_g"] == 30_000_000
    assert w.argosy.batch == 2
    stop_supervised!(Watch)

    w =
      put_in(w.argosy.stern["service"], %{
        Loom.Service.get(w)
        | "step" => "fueling",
          "pump_at" => 7 * @day
      })

    Snapshot.save!(path, w)
    :atomics.put(t, 1, 7 * @day + 300)
    back = start_supervised!({Watch, opts})
    w = Watch.read(back)
    assert w.argosy.batch == 3
    assert Loom.Mass.to_kg(w.argosy.delivered) == 12000
    assert Loom.Tank.stock_kg(w.argosy.tank) == 60000
    assert w.argosy.raw_ice["Y"]["pending_g"] == 18_000_000
    assert Loom.Service.get(w)["step"] == "disconnect"
    assert Snapshot.load!(path, 0) == w
    assert Flight.advance(w, 8 * @day) == w
  end

  test "an empty assay settles without issuing a zero-gram batch" do
    lot = Map.put(ice("A", 0), "recoverable", 0.0)
    w = yard([lot]) |> Refinery.book() |> Flight.advance(3 * @day)
    assert w.argosy.batch == 0
    assert w.argosy.raw_ice["A"]["state"] == "settled"
    assert w.argosy.raw_ice["A"]["residue_g"] == 100_000_000
  end

  test "timed watch and immutable forecast see a deadline without polling or a viewer" do
    w = yard([ice("A", 0, 146_631.491)]) |> Refinery.book()
    lot = w.argosy.raw_ice["A"]
    assert lot["yield_g"] == 65_984_171
    assert lot["finish_at"] == ceil(146_631.491 * 259_200 / 100_000)
    plan = Forecast.project(w, lot["finish_at"] - 100)
    assert Enum.at(plan.samples, 99).stock == 48000
    assert Enum.at(plan.samples, 100).stock == 60000
    assert w.argosy.batch == 0
    assert Loom.Timetable.advance(w, lot["finish_at"]).argosy.batch == 1
  end
end
