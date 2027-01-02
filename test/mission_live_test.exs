defmodule LoomWeb.MissionLiveTest do
  use ExUnit.Case
  import Phoenix.LiveViewTest
  import Phoenix.ConnTest
  @endpoint LoomWeb.Endpoint
  @moduletag :tmp_dir

  setup %{tmp_dir: dir} do
    now = :atomics.new(1, signed: true)

    start_supervised!(
      {Loom.Watch,
       name: Loom.Watch,
       path: Path.join(dir, "quay.json"),
       automatic: false,
       clock: fn -> :atomics.get(now, 1) end}
    )

    %{clock: now}
  end

  test "the quay and Returns share an arrival control, held while flight is offline" do
    for path <- ["/", "/returns"] do
      {:ok, view, _} = live(build_conn(), path)
      assert has_element?(view, "button#pop-dredger[disabled]", "Pop in a Dredger")
      assert render_click(view, :pop_dredger) =~ "Flight host offline."
    end
  end

  test "without the private model the observation deck opens on its first still" do
    {:ok, view, _} = live(build_conn(), "/")
    assert has_element?(view, "#frame-landfall")
    refute has_element?(view, "loom-model")
  end

  describe "with the models beside the snapshot" do
    setup %{tmp_dir: dir} do
      saved = Application.fetch_env!(:loom, :snapshot)
      on_exit(fn -> Application.put_env(:loom, :snapshot, saved) end)
      Application.put_env(:loom, :snapshot, Path.join(dir, "quay.json"))
      File.mkdir_p!(Path.join(dir, "models"))

      for name <- LoomWeb.Models.served(),
          do: File.write!(Path.join([dir, "models", name]), "glTF")

      File.write!(Path.join(dir, "models/other.glb"), "private")
      :ok
    end

    test "only the named models are served, never their neighbours or the snapshot" do
      for name <- ~w(argosy.glb skiff-fleet.glb dispatch-pod.glb),
          do: assert(build_conn() |> get("/models/" <> name) |> response(200) == "glTF")

      for path <- ["/models/other.glb", "/models/quay.json", "/models/..%2fquay.json"] do
        status =
          try do
            get(build_conn(), path).status
          rescue
            error -> Plug.Exception.status(error)
          end

        assert status in [400, 404]
      end
    end

    test "the model reads the same hangars and propellant as the quay, and only reads" do
      :sys.replace_state(Loom.Watch, fn state ->
        [first | rest] = Enum.map(state.world.skiffs, &%{&1 | activity: %Loom.MailRun{}})

        visit = %Loom.Refueling{
          request: %Loom.Refueling.Request{requested_at: 0},
          phase: :approaching,
          reservation: %Loom.Refueling.Reservation{hangar_id: 4}
        }

        put_in(state.world.skiffs, [%{first | activity: visit} | rest])
      end)

      before = Loom.Watch.read()
      {:ok, view, _} = live(build_conn(), "/")
      assert has_element?(view, "#live-h4[note='Skiff 01 · Approach']")
      refute has_element?(view, "#live-h4[value]")
      assert has_element?(view, "#live-h5[note=Available]")
      kg = trunc(before.argosy.gauge.fuel_kg)
      assert has_element?(view, "#live-propellant[value='#{kg}']")
      assert Loom.Watch.read() == before
    end

    test "each Skiff's page shows its own fuel and parcel, and only reads" do
      :sys.replace_state(Loom.Watch, fn state ->
        [first, second | rest] = state.world.skiffs
        full = Loom.Skiff.with_fuel(first, Loom.Mass.grams(175_440))
        low = Loom.Skiff.with_fuel(second, Loom.Mass.kg(85))
        aboard = %Loom.CargoHold{payload: Loom.Post.parcel(state.world, full)}
        put_in(state.world.skiffs, [%{full | cargo: aboard}, low | rest])
      end)

      before = Loom.Watch.read()
      {:ok, view, _} = live(build_conn(), "/fleet/1")
      assert has_element?(view, "#skiff-live-1[label='Skiff 01']")
      assert has_element?(view, "#skiff-propellant[value='175'][max='200'][state=active]")
      assert has_element?(view, "#skiff-parcel[label='Parcel P1-0001']:not([away])")

      render_patch(view, "/fleet/2")
      assert has_element?(view, "#skiff-live-2[label='Skiff 02']")
      refute has_element?(view, "#skiff-live-1")
      assert has_element?(view, "#skiff-propellant[value='85'][state=attention]")
      assert has_element?(view, "#skiff-parcel[away]")
      assert Loom.Watch.read() == before
    end

    test "a Skiff missing its parcel model shows the still, never an empty cradle", %{
      tmp_dir: dir
    } do
      File.rm!(Path.join(dir, "models/dispatch-pod.glb"))
      {:ok, view, _} = live(build_conn(), "/fleet/3")
      assert has_element?(view, "img[src='/art/skiff-03.webp']")
      refute has_element?(view, "loom-model")
    end

    test "the finish and the stills belong to one viewer" do
      {:ok, viewer, _} = live(build_conn(), "/")
      {:ok, other, _} = live(build_conn(), "/")
      viewer |> element("#finish") |> render_click()
      assert has_element?(viewer, "loom-model[look=solid]")
      assert has_element?(other, "loom-model[look=light]")
      render_click(viewer, :frame, %{"index" => "1"})
      assert has_element?(viewer, "#frame-landfall")
      refute has_element?(viewer, "loom-model")
      assert has_element?(other, "loom-model")
    end
  end

  test "the replay deep link serves the recording even before LiveView connects" do
    page = build_conn() |> get("/ashgrove?view=pickup") |> html_response(200)
    assert page =~ ~s(id="ring-film")
    refute page =~ ~s(id="ring-state")
  end

  test "watching Ring Eight or seeking the film cannot start a job", %{tmp_dir: dir} do
    path = Path.join(dir, "commission")
    station = start_supervised!({Loom.RingStation, key: "local-test", path: path, port: 0})
    {_, pid, _, _} = List.keyfind(Supervisor.which_children(station), Loom.RingWatch, 0)
    before = :sys.get_state(pid)
    {:ok, viewer, _} = live(build_conn(), "/")
    viewer |> element("#ring-link") |> render_click()
    assert_patch(viewer, "/ashgrove")
    assert has_element?(viewer, "#line-state", "Work on hold")
    viewer |> element("#bay-25") |> render_click()
    assert has_element?(viewer, "#yard-why", "eight drones clear")
    viewer |> element("#freight-link") |> render_click()
    assert has_element?(viewer, "#ring-state", "Waiting for Unreal")
    assert has_element?(viewer, "#ring-pad-6", "Standby")
    assert has_element?(viewer, "#ring-pad-6", "110.00 kg")
    viewer |> element("#pickup-review") |> render_click()
    assert_patch(viewer, "/ashgrove?view=pickup")
    assert has_element?(viewer, "#ring-film video[src='/art/ring-pickup.mp4']")
    refute has_element?(viewer, "#ring-state")
    viewer |> element("#freight-link") |> render_click()
    send(viewer.pid, :refresh)
    assert has_element?(viewer, "#ring-state", "Waiting for Unreal")
    assert :sys.get_state(pid) == before
    refute File.exists?(path <> ".foreman")
  end

  test "receiver tuning and the five-caller drill are local to a viewer" do
    before = Loom.Watch.read()
    {:ok, viewer, _} = live(build_conn(), "/")
    viewer |> element("#open-radio") |> render_click()
    assert_patch(viewer, "/radio")
    assert has_element?(viewer, "#receiver-dial", "402.250 MHz")
    {:ok, other, _} = live(build_conn(), "/radio")
    viewer |> element("#radio-drill") |> render_click()
    assert has_element?(viewer, "#receiver", "Isolated drill")
    assert has_element?(viewer, "#caller-5", "Calling")
    assert has_element?(viewer, "#air-log", "Skiff 05")
    viewer |> form("#receiver-dial", station: "2", band: "tower") |> render_change()
    assert has_element?(viewer, ".rx-empty")
    refute has_element?(other, "#receiver", "Isolated drill")
    viewer |> element("button", "Return to live") |> render_click()
    refute has_element?(viewer, "#receiver", "Isolated drill")
    assert Loom.Watch.read() == before
  end

  test "a tuned listener sees the controller's spoken words without learning future grants" do
    w = Loom.QuayRadio.drill(100)

    render_at = fn t ->
      render_component(&LoomWeb.Instruments.receiver/1,
        desk: w,
        now: t,
        drill: 100,
        station: 5,
        band: "tower"
      )
    end

    assert render_at.(104) =~ "4 replies queued"
    assert render_at.(104) =~ "Skiff 01,…"
    refute render_at.(104) =~ "hangar 01"
    assert render_at.(107) =~ "Overheard"
    assert render_at.(107) =~ "hangar 01"
    refute render_at.(107) =~ "hangar 05"
    assert render_at.(125) =~ "To you"
    assert render_at.(125) =~ "Five readbacks complete"
  end

  test "maintenance shows each job, reserve and hangar without claiming a Skiff identity" do
    :sys.replace_state(Loom.Watch, fn state ->
      w = Loom.Maintenance.install(state.world)
      dt = w.maintenance["dt-01"] |> Map.put("step", "waiting") |> Map.put("requested", 0)
      welder = w.maintenance["welder-01"] |> Map.put("step", "gallery") |> Map.put("requested", 0)
      skiffs = Enum.map(w.skiffs, &%{&1 | activity: %Loom.MailRun{}})

      %{
        state
        | world: %{
            w
            | skiffs: skiffs,
              maintenance: Map.merge(w.maintenance, %{"dt-01" => dt, "welder-01" => welder})
          }
      }
    end)

    {:ok, view, _} = live(build_conn(), "/")
    assert has_element?(view, ".queue a[href='/works']", "DT-01 / 01")
    assert has_element?(view, ".berths a[href='/works']", "Welder 01")
    render_patch(view, "/works")
    assert has_element?(view, "#welder-01", "H01 assigned")
    assert has_element?(view, "#dt-01", "waiting for H02")
    assert has_element?(view, "#dt-03", "Proof pad 3A")
    assert has_element?(view, "#maintenance", "2 of 3")
  end

  test "refinery shows an accepted lot, isolates held output and never mutates the watch on read",
       %{clock: clock} do
    {:ok, 1000} = GenServer.call(Loom.Watch, {:reserve_stern, "D07-0001", 1000})

    catch1 = %{
      id: "ICE-0001",
      name: "Split Keel",
      mass_kg: 100_000,
      variant: "SplitKeel",
      recoverable: 0.6,
      accepted_at: 0
    }

    :ok = GenServer.call(Loom.Watch, {:stern_stage, "D07-0001", "accepted", catch1})
    before = Loom.Watch.read()
    {:ok, view, _} = live(build_conn(), "/refinery")
    assert has_element?(view, ".works", "Split Keel")
    assert has_element?(view, "#lot-ICE-0001", "45,000 kg")
    assert has_element?(view, "#lot-ICE-0001", "Transferred to TK-01 · 0 kg")
    assert Loom.Watch.read() == before
    :atomics.put(clock, 1, 259_200)
    Loom.Watch.tick()
    send(view.pid, :refresh)
    assert has_element?(view, "#lot-ICE-0001", "Delivered")
    assert has_element?(view, "#lot-ICE-0001", "Transferred to TK-01 · 45,000 kg")
    assert has_element?(view, "#lot-ICE-0001", "batch 1")
  end

  test "map is read-only and offers no fake flight when Unreal is offline" do
    before = Loom.Watch.read()
    {:ok, view, _} = live(build_conn(), "/map/1")
    assert has_element?(view, "#flight-chart[data-id='1']")
    assert has_element?(view, ".track-state", "Awaiting telemetry")
    view |> element(".choose a[href='/map/8']") |> render_click()
    assert has_element?(view, "#flight-chart[data-id='8']")
    assert has_element?(view, ".navigator a[href='/fleet/8']")
    assert Loom.Watch.read() == before
  end

  test "readiness requires a responsive watch and leaves the world untouched" do
    before = Loom.Watch.read()
    assert response(get(build_conn(), "/healthz"), 200) == "ok"
    assert Loom.Watch.read() == before
    stop_supervised!(Loom.Watch)
    assert response(get(build_conn(), "/healthz"), 503) == "unavailable"
  end

  test "one click fills the shared tank and a delayed second click cannot top it up again", %{
    clock: clock
  } do
    {:ok, view, _} = live(build_conn(), "/")
    {:ok, other, _} = live(build_conn(), "/")
    view |> element("#refill[label='Refill Argosy (test)']") |> render_click()
    assert has_element?(view, "#refill[disabled][label='Argosy is full']")
    assert has_element?(view, "#propellant[value='60000'][max='60000']")
    assert has_element?(view, ".log", "Batch 1 received · 12000 kg")

    :atomics.put(clock, 1, 31)
    Loom.Watch.tick()
    render_click(other, "refill", %{"batch" => "1"})
    assert has_element?(other, "#propellant[value='59960']")
    assert has_element?(other, "#refill:not([disabled])")
    assert Loom.Watch.read().argosy.batch == 1
  end

  test "only the Quay can request the displayed batch and no browser can set the mass" do
    {:ok, forecast, _} = live(build_conn(), "/forecast")
    render_click(forecast, "refill", %{"batch" => "1"})
    {:ok, quay, _} = live(build_conn(), "/")
    render_click(quay, "refill", %{"batch" => "2"})
    assert Loom.Watch.read().argosy.batch == 0
    render_click(quay, "refill", %{"batch" => "1", "kg" => "1000000"})
    assert Loom.Tank.stock_kg(Loom.Watch.read().argosy.tank) == 60_000
  end

  test "refilling a stalled quay clears the next six ships without resetting departures", %{
    clock: clock
  } do
    :atomics.put(clock, 1, 86_400)
    Loom.Watch.tick()
    stopped = Loom.Watch.read()
    {:ok, view, _} = live(build_conn(), "/")
    assert has_element?(view, ".queue", "Awaiting refinery supply")
    view |> element("#refill") |> render_click()
    assert has_element?(view, ".deck", "6 / 6 assigned")
    assert Loom.Watch.read().argosy.departures == stopped.argosy.departures
  end

  test "the Director can follow a waiting Skiff without touching simulation state" do
    before = Loom.Watch.read()
    {:ok, view, html} = live(build_conn(), "/")
    assert html =~ "6 / 6 assigned"
    view |> element(".queue a", "Skiff 07") |> render_click()
    assert_patch(view, "/fleet/7")
    assert has_element?(view, "img[src='/art/skiff-07.webp']")
    assert has_element?(view, ".ship-readings", "Queue position 1")
    assert has_element?(view, ".log", "Requesting 100 kg")
    assert has_element?(view, ".log", "hold outside the lanes")
    refute has_element?(view, ".log", "Skiff 08")
    view |> element(".clear") |> render_click()
    assert has_element?(view, ".log", "Skiff 08")
    assert Loom.Watch.read() == before
  end

  test "pausing one receiver leaves another live and the quay keeps moving", %{clock: clock} do
    {:ok, first, _} = live(build_conn(), "/")
    {:ok, other, _} = live(build_conn(), "/")
    first |> element("button[aria-label='Pause radio']") |> render_click()
    :atomics.put(clock, 1, 11)
    Loom.Watch.tick()
    send(first.pid, :refresh)
    send(other.pid, :refresh)
    assert has_element?(first, ".berths", "Fueling")
    refute has_element?(first, ".log", "Docked at H1")
    assert has_element?(other, ".log", "Docked at H1")
    first |> element("button[aria-label='Resume radio']") |> render_click()
    assert has_element?(first, ".log", "Docked at H1")
    first |> form("#tune", id: "8") |> render_change()
    refute has_element?(first, ".log", "Docked at H1")
  end

  test "the still viewer and forecast are independent of the current world" do
    before = Loom.Watch.read()
    {:ok, view, _} = live(build_conn(), "/")
    view |> element("[aria-label='Hangar deck']") |> render_click()
    assert has_element?(view, "img[src='/art/quay.webp']")
    view |> element("nav a", "Forecast") |> render_click()
    assert_patch(view, "/forecast")
    view |> form("#projection", offset: "180") |> render_change()
    assert has_element?(view, "#projection", "+180s")
    view |> element("button", "Recalculate") |> render_click()
    assert has_element?(view, "#projection", "+0s")
    assert Loom.Watch.read() == before
  end
end
