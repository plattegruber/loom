defmodule LoomWeb.WatchLookTest do
  use ExUnit.Case
  import Phoenix.LiveViewTest
  import Phoenix.ConnTest
  alias Loom.{Flight, Snapshot, Universe, Watch}
  alias LoomWeb.{Lookout, RingPanel}
  @endpoint LoomWeb.Endpoint
  @moduletag :tmp_dir

  # Seconds since 1970 at 15:21 UTC on 1 January 2027.
  @stopped 1_798_816_860

  test "flight that stops is remembered through a restart, and not moved by looking", %{
    tmp_dir: dir
  } do
    path = Path.join(dir, "quay.json")
    clock = :atomics.new(1, signed: true)
    :atomics.put(clock, 1, @stopped)
    Snapshot.save!(path, Universe.new(@stopped))
    opts = [path: path, physical: true, automatic: false, clock: fn -> :atomics.get(clock, 1) end]
    {:ok, watch} = Watch.start_link(opts)

    # A watch that has seen no flight cannot say when it ended.
    GenServer.call(watch, {:flying, false})
    assert Watch.read(watch).flight == nil
    GenServer.call(watch, {:flying, true})
    GenServer.call(watch, {:flying, false})
    :atomics.add(clock, 1, 500)
    GenServer.call(watch, {:flying, false})
    assert Watch.read(watch).flight == {:held, @stopped}
    GenServer.stop(watch)

    {:ok, watch} = Watch.start_link(opts)
    GenServer.call(watch, {:flying, false})
    assert Watch.read(watch).flight == {:held, @stopped}
    GenServer.call(watch, {:flying, true})
    assert Watch.read(watch).flight == :flying
    GenServer.stop(watch)
  end

  test "held flight says since when, or falls back to the last radio call" do
    w = Universe.new(@stopped)
    tomorrow = @stopped + 43_000

    assert {"Nothing has moved since 15:21 UTC", ""} =
             Lookout.stopped(
               Flight.witness(%{w | flight: :flying}, false, @stopped),
               @stopped + 60
             )

    assert {"Nothing has moved since 15:21 UTC on 1 Jan", ""} =
             Lookout.stopped(%{w | flight: {:held, @stopped}}, tomorrow)

    assert {"Nothing is moving", "The last radio call was at 15:21 UTC on 1 Jan. "} =
             Lookout.stopped(w, tomorrow)

    assert {"Nothing is moving", ""} = Lookout.stopped(%{w | radio: []}, tomorrow)
  end

  test "every Dredger has its own mark, where it really is" do
    w = Universe.new(@stopped)

    dredger = fn visit, p ->
      %{visit: visit, position: p, range: 1.0, speed: 0.0, slot: 0, ready: false, physics: false}
    end

    sight = %{
      world: w,
      ships: [],
      customers: [],
      queue: [],
      tug: %{
        position: [335, -25_000, 135],
        beam: nil,
        service: nil,
        phase: "clear",
        physics: false
      },
      incoming: [
        dredger.("D07-0007", [500, 9_000, 50]),
        dredger.("D07-0008", [-30_000, 8_000, 50])
      ],
      line: nil,
      pace: %Loom.Pace{},
      flight: 0,
      now: @stopped
    }

    assert [
             %{name: "Dredger 07", p: [335, -25_000, 135]},
             %{name: "D07-0007", p: [500, 9_000, 50]},
             %{name: "D07-0008", p: [-30_000, 8_000, 50]}
           ] = Lookout.view(sight, nil).far
  end

  test "held flight has no now" do
    leaving = %Loom.Lookout.Moment{
      id: "skiff-1",
      subject: {:skiff, 1},
      event: {:backs_out, 2},
      measure: :now
    }

    assert {"Now", _} = Lookout.measure(leaving, 8)
    assert {"At once", "when flight resumes"} = Lookout.measure(leaving, 0)
  end

  test "Ashgrove reads as held or at work, not as its first finished truss" do
    done = %{stage: "7", withdrawal_m: [], installed: %{1 => :truss}, owner: :host}
    crews = %{2 => %{}, 3 => %{}}

    assert RingPanel.work(Map.put(done, :line, %{crews: crews, online: false})) ==
             "Work on hold · 2 crews"

    assert RingPanel.work(Map.put(done, :line, %{crews: crews, online: true})) ==
             "2 crews at work"

    assert RingPanel.work(nil) == "Watch unavailable"
  end

  describe "the page" do
    setup %{tmp_dir: dir} do
      now = System.system_time(:second)

      start_supervised!(
        {Watch,
         name: Watch, path: Path.join(dir, "quay.json"), automatic: false, clock: fn -> now end}
      )

      :ok
    end

    test "without Unreal it runs on the clock and offers no camera keys" do
      {:ok, view, html} = live(build_conn(), "/watch")
      assert html =~ "Running on the clock"
      refute has_element?(view, "kbd")
      assert has_element?(view, "nav a[aria-current=page]", "Watch")
    end

    test "the radio line names a Skiff as every other page does" do
      :sys.replace_state(Watch, fn state ->
        %{state | world: Universe.transmit(state.world, 2, "Skiff 2", "Clear of H3.")}
      end)

      {:ok, view, _} = live(build_conn(), "/watch")
      assert has_element?(view, ".last-call b", "Skiff 02")
    end

    test "pressing a moment keeps it in the headline until it is pressed again" do
      {:ok, view, _} = live(build_conn(), "/watch")
      before = Watch.read()
      assert has_element?(view, "h1", "Skiff 01 docks at H01")
      view |> element("#moment-skiff-4 button") |> render_click()
      assert has_element?(view, "h1", "Skiff 04 docks at H04")
      assert has_element?(view, "#moment-skiff-4 button[aria-pressed=true]")
      assert has_element?(view, "#watch-chart[data-id='4']")
      view |> element("#moment-skiff-4 button") |> render_click()
      assert has_element?(view, "h1", "Skiff 01 docks at H01")
      assert render_click(view, "watch", %{"id" => "nobody"}) =~ "Skiff 01 docks at H01"
      assert Watch.read() == before
    end
  end
end
