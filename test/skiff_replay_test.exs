defmodule Loom.SkiffReplayTest do
  use ExUnit.Case, async: true
  @moduletag :tmp_dir
  import Phoenix.LiveViewTest, only: [render_component: 2]
  alias Loom.{Flight, MailRun, Mass, Post, Propellant, Skiff, Snapshot, Universe}

  # These are accepted physical events. The ActorSync boundary has separate evidence tests.
  defp report(w, event, at) do
    tag = Flight.visit(hd(w.skiffs))
    assert {:ok, next} = Flight.settle(w, tag, event, at)
    assert :hold == Flight.settle(next, tag, event, at)
    next
  end

  defp trip do
    w = Universe.new(100)
    ship = Skiff.with_fuel(%{hd(w.skiffs) | activity: %MailRun{}}, Mass.kg(200))
    initial = %{w | skiffs: [ship], post_a: Map.take(w.post_a, [Post.label(ship)])}

    events = [
      &report(&1, "collected", 101),
      &Propellant.meter(&1, %{1 => 110_000}, 102),
      &Flight.advance(&1, 105),
      &Flight.advance(&1, 109),
      &Flight.advance(&1, 111),
      &report(&1, "docked", 112),
      &Flight.advance(&1, 119),
      &Flight.advance(&1, 167),
      &report(&1, "lane_clear", 168),
      &report(&1, "delivered", 169)
    ]

    {initial, events}
  end

  test "a pilot acts on its own reserve and keeps the parcel obligation through a visit" do
    {initial, events} = trip()
    empty = hd(initial.skiffs)
    order = empty.current_delivery.directive
    loaded = hd(run(initial, Enum.take(events, 1)).skiffs)
    assert :await_order == Skiff.next_action(Skiff.new(9))

    for {ship, action} <- [{empty, :collect}, {loaded, :deliver}],
        grams <- [0, 89_999, 90_000, 90_001, 200_000] do
      s = Skiff.with_fuel(ship, Mass.grams(grams))
      assert Skiff.mail_action(s) == {action, order}
      expected = if grams <= 90_000, do: {:request_fuel, :low_reserve}, else: {action, order}
      assert Skiff.next_action(s) == expected
    end

    waiting = %{loaded | activity: Loom.Refueling.request(102)}
    assert Skiff.next_action(waiting) == :wait_for_berth

    for {step, action} <- [
          {5, :approach},
          {6, :stay_connected},
          {7, :stay_connected},
          {8, :clear_lane}
        ] do
      ship = hd(run(initial, Enum.take(events, step)).skiffs)
      assert Skiff.next_action(ship) == {action, ship.activity.reservation}
      assert Skiff.mail_action(ship) == {:deliver, order}
    end

    cleared = hd(run(initial, Enum.take(events, 9)).skiffs)
    assert Skiff.next_action(cleared) == {:deliver, order}
  end

  test "corrupt counters are rejected at recovery, never clamped or silently reset", %{
    tmp_dir: dir
  } do
    w = Universe.new(0)
    path = Path.join(dir, "shift.json")
    Snapshot.save!(path, w)
    data = Jason.decode!(File.read!(path))

    for key <- ["deliveries", "departures", "batch"], bad <- [-14_234, 1.5, "1", nil] do
      fields =
        if key == "deliveries", do: ["world", "skiffs", Access.at(0), key], else: ["world", key]

      File.write!(path, Jason.encode!(put_in(data, fields, bad)))
      assert_raise ArgumentError, ~r/#{key}/, fn -> Snapshot.load!(path, 0) end
    end

    # Missing and malformed are distinct. The oldest saves predate the postal service.
    old =
      update_in(data, ["world", "skiffs"], fn rows ->
        Enum.map(rows, &Map.delete(&1, "deliveries"))
      end)

    File.write!(path, Jason.encode!(old))
    assert Snapshot.load!(path, 0) == w
  end

  defp run(w, events), do: Enum.reduce(events, w, fn step, world -> step.(world) end)

  test "restarting at every event boundary gives the same receipt, fuel, queue and radio", %{
    tmp_dir: dir
  } do
    {initial, events} = trip()
    final = run(initial, events)
    assert hd(final.skiffs).deliveries == 1
    assert final.argosy.delivered == Mass.kg(110)
    assert final.post_b["1"].id == "P1-0001"
    assert map_size(final.post_a) == 1
    path = Path.join(dir, "shift.json")

    for boundary <- 0..length(events) do
      {before, after_restart} = Enum.split(events, boundary)
      paused = run(initial, before)
      Snapshot.save!(path, paused)
      restored = Snapshot.load!(path, paused.at)
      assert restored == paused
      assert run(restored, after_restart) == final
    end
  end

  test "the live fleet panel renders the actual transfer with and without an Unreal connection" do
    {initial, events} = trip()
    w = run(initial, Enum.take(events, 7))

    for linked <- [0, 1] do
      html =
        render_component(&LoomWeb.Instruments.fleet/1,
          flight: linked,
          modelled: false,
          finished: false,
          skiffs: w.skiffs,
          desk: w,
          channel: nil,
          ship: hd(w.skiffs),
          now: 119,
          queue: [],
          hold: nil
        )

      assert html =~ "14 kg received"
    end
  end
end
