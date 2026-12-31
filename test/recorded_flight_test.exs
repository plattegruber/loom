defmodule Loom.RecordedFlightTest do
  use ExUnit.Case
  alias Loom.{Flight, MailRun, Mass, Skiff, Snapshot, Universe, Vehicle, Watch}
  @moduletag :tmp_dir

  # Recorded at Flight.report/3 in the isolated W7 Unreal run. Only the evidence
  # used by the postal adapter is retained. No server, socket or credentials.
  @path Path.join(__DIR__, "fixtures/skiff-01-trip.json")
  defp report(row, message) do
    key = row["message"]["entity_id"]
    hull = %{"motion" => row["motion"], "fields" => %{"meter" => row["meter"]}}
    checkpoint = %{entities: %{key => hull}, grants: %{key => %{seq: row["grant"]}}}
    {^checkpoint, result} = Flight.report(checkpoint, message, :live)
    result
  end

  test "measured contacts survive a lost reply and restart without repeating custody or burn", %{
    tmp_dir: dir
  } do
    [pickup, delivery] = File.read!(@path) |> Jason.decode!()
    collect = pickup["message"]
    deliver = delivery["message"]
    t = div(collect["at"], 1000)
    path = Path.join(dir, "receipt.json")
    w = Universe.new(t)
    skiff = Skiff.with_fuel(%{hd(w.skiffs) | activity: %MailRun{}}, Mass.kg(200))
    Snapshot.save!(path, %{w | skiffs: [skiff], post_a: Map.take(w.post_a, ["P1-0001"])})

    start = fn at ->
      start_supervised!(
        {Watch, name: Watch, path: path, automatic: false, physical: true, clock: fn -> at end}
      )
    end

    start.(t)
    assert report(pickup, deliver) == "hold"
    assert report(%{pickup | "grant" => 0}, collect) == "hold"
    assert report(pickup, %{collect | "at" => pickup["motion"]["at"] - 701}) == "hold"
    assert hd(Watch.read().skiffs).cargo.payload == nil
    assert report(pickup, collect) == "confirmed"
    stop_supervised!(Watch)
    start.(div(deliver["at"], 1000))
    assert report(pickup, collect) == "hold"
    assert hd(Watch.read().skiffs).cargo.payload.id == "P1-0001"
    assert report(delivery, deliver) == "confirmed"
    assert report(delivery, deliver) == "hold"
    assert report(pickup, collect) == "hold"
    final = Watch.read()
    ship = hd(final.skiffs)
    assert ship.deliveries == 1
    assert ship.cargo.payload == nil
    assert final.post_b["1"].id == "P1-0001"
    assert Map.keys(final.post_a) == ["P1-0002"]
    assert ship.vehicle.burned == Mass.kg(delivery["meter"])
    assert Mass.add(Vehicle.fuel(ship.vehicle), ship.vehicle.burned) == Mass.kg(200)
  end
end
