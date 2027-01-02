defmodule Loom.LookoutTest do
  use ExUnit.Case, async: true
  alias Loom.{BerthRegister, Chart, Lookout, MailRun, Mass, Refueling, Skiff, Universe}

  @now 10_000

  defp world(changes \\ %{}) do
    w = Universe.new(0)

    skiffs =
      for s <- w.skiffs do
        s = Skiff.with_fuel(%{s | activity: %MailRun{}}, Mass.kg(150))
        Map.get(changes, s.id, & &1).(s)
      end

    %{w | skiffs: skiffs}
  end

  defp at_berth(s, bay), do: %{s | activity: s |> queued(0) |> Refueling.reserve(bay)}
  defp queued(_, at), do: Refueling.request(at)

  defp fueling(s, bay, due) do
    visit = s |> queued(0) |> Refueling.reserve(bay) |> Refueling.connect(@now)
    %{s | activity: %{visit | due_at: due}}
  end

  defp sight(w, changes \\ %{}) do
    flying = Map.get(changes, :flying, 1..8)
    places = Map.get(changes, :places, %{})

    status = %{
      owners: Map.new(1..8, &{Loom.Flight.id(&1), if(&1 in flying, do: :physics, else: :host)}),
      entities:
        Map.new(1..8, fn id ->
          p = Map.get(places, id, [-91.0, 343.0 + 18 * (id - 1), 26.0])

          {Loom.Flight.id(id),
           %{"motion" => %{"p" => p, "v" => [0.0, 0, 0], "q" => [0, 0, 0, 1]}}}
        end)
    }

    customers = BerthRegister.customers(w)

    %{
      world: w,
      ships: Chart.snapshot(w, status).ships,
      customers: customers,
      queue: BerthRegister.queue(customers),
      tug: nil,
      incoming: [],
      line: nil,
      pace: %Loom.Pace{},
      flight: Enum.count(flying),
      now: @now
    }
    |> Map.merge(Map.drop(changes, [:flying, :places]))
  end

  defp tug(more) do
    Map.merge(
      %{
        beam: nil,
        service: nil,
        phase: "approach",
        physics: true,
        speed: 0.0,
        distance: 0.0,
        remaining: 0.0,
        position: [0, 0, 0]
      },
      more
    )
  end

  defp beam(seconds),
    do: tug(%{beam: %{step: "light", seconds: seconds, window: 300}, service: "ready"})

  defp of(moments, id), do: Enum.find(moments, &(&1.id == id))

  test "a mail stop shows the measured distance and never a time" do
    moments = Lookout.upcoming(sight(world(), %{places: %{1 => [-48.0, 343.0, 26.0]}}))

    assert %{event: {:collects, "A"}, measure: {:away, 30.0}, rare: false} =
             of(moments, "skiff-1")

    assert hd(moments).id == "skiff-1"
    refute Enum.any?(moments, &match?({:left, _}, &1.measure))
  end

  test "a connected pump and an open beam window have known ends" do
    w = world(%{2 => &fueling(&1, 3, @now + 47)})
    moments = Lookout.upcoming(sight(w, %{tug: beam(242.4)}))
    assert %{event: {:fills, 3}, measure: {:left, 47}} = of(moments, "skiff-2")
    assert %{event: :leaves_beam, measure: {:left, 58}} = of(moments, "dredger")
  end

  test "the lead is something about to happen, then something under way, then the mail" do
    docking = world(%{2 => &at_berth(&1, 3)})
    near = %{places: %{2 => [60.0, -419.38, -0.16]}}
    joint = %{crews: %{3 => %{bay: 2, name: "Lower the magnet", joining: true}}}

    both = Lookout.upcoming(sight(docking, Map.put(near, :line, joint)))
    assert hd(both).id == "ring"
    assert Lookout.lead(both).event == {:docks, 3}
    assert Lookout.lead(Lookout.upcoming(sight(world(), %{line: joint}))).id == "ring"
    assert %{rare: false} = Lookout.lead(Lookout.upcoming(sight(world())))
  end

  test "a Dredger hours away stays on the list but does not take the lead" do
    far = tug(%{remaining: 50_000.0, speed: 60.0})
    moments = Lookout.upcoming(sight(world(), %{tug: far}))
    assert of(moments, "dredger")
    refute Lookout.lead(moments).id == "dredger"
  end

  test "a Skiff that Unreal is not flying has no next moment and is named as still" do
    s = sight(world(), %{flying: 1..7})
    refute of(Lookout.upcoming(s), "skiff-8")
    assert {:not_flying, [8]} in Lookout.held_up(s)
  end

  test "with every flight held, last positions say what comes first when it resumes" do
    s = sight(world(), %{flying: [], tug: beam(242) |> Map.put(:physics, false)})
    assert %{measure: {:left, 58}} = of(Lookout.upcoming(s), "dredger")
    assert of(Lookout.upcoming(s), "skiff-8")
    assert Lookout.held_up(s) == []
  end

  test "a pump that keeps running without Unreal is not something flight has to resume for" do
    s = sight(world(%{2 => &fueling(&1, 3, @now + 47)}), %{flying: []})
    refute of(Lookout.upcoming(s), "skiff-2")
    assert {:fills, 2, 3, 47} in Lookout.carries_on(s)
  end

  test "each ship in the queue has its own reason" do
    full = Map.new(1..6, fn id -> {id, &at_berth(&1, id)} end)

    w =
      world(
        Map.merge(full, %{
          7 => &%{&1 | activity: queued(&1, 5)},
          8 => &%{&1 | activity: queued(&1, 6)}
        })
      )

    assert [{:queue, %{id: 7}, :occupied}, {:queue, %{id: 8}, {:behind, 7}}] =
             Lookout.held_up(sight(w))

    short = put_in(world(%{7 => &%{&1 | activity: queued(&1, 5)}}).argosy.gauge.fuel_kg, 10)
    assert [{:queue, %{id: 7}, :insufficient_fuel}] = Lookout.held_up(sight(short))
  end

  test "waiting trusses and Dredgers name who holds the way" do
    line = %{
      crews: %{},
      traffic: %{
        crossing: 7111,
        jobs: [%{stage: :waiting, serial: 7121}, %{stage: :crossing, serial: 7111}]
      }
    }

    w = put_in(world().argosy.stern, %{"visit" => "D07-0006"})
    parked = %{visit: "D07-0007", ready: true, physics: true, range: 0.0, speed: 0.0, slot: 0}

    assert [{:stern, ["D07-0007"], "D07-0006"}, {:crossing, [7121], 7111}] =
             Lookout.held_up(sight(w, %{line: line, incoming: [parked]}))
  end

  test "the timetable knows every deadline when Unreal is not part of the watch" do
    moments =
      Lookout.upcoming(
        sight(world(%{3 => &put_in(&1.activity.due_at, @now + 9)}), %{flight: nil})
      )

    assert [%{id: "skiff-3", event: :calls, measure: {:left, 9}}] = moments
  end
end
