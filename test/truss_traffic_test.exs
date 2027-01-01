defmodule Loom.TrussTrafficTest do
  use ExUnit.Case, async: true
  alias Loom.{RingLine, RingProduction, Flight, Radio}
  import Phoenix.LiveViewTest

  defp observe(line, t, rows, opts \\ []) do
    id = RingLine.id()

    fields = %{
      "order" => Keyword.get(opts, :order, RingProduction.order(line)),
      "progress" => "F2|" <> rows
    }

    s = %{
      at: t * 1000,
      owners: %{id => Keyword.get(opts, :owner, :physics)},
      entities: %{id => %{"fields" => fields}}
    }

    RingProduction.observe(
      line,
      s,
      opts[:service],
      Keyword.get(opts, :ready, fn _, _ -> true end)
    )
  end

  defp step(line, t, rows, opts \\ []), do: elem(observe(line, t, rows, opts), 0)

  defp start(opts \\ []) do
    base = %{first: 12, runs: %{}, steps: Map.new(12..36, &{&1, -1}), receipts: %{}, held: %{}}
    step(base, 0, "W,0,0,0,0;D,2", opts)
  end

  defp one(n), do: "+1,12,-1,0,0,0,200;T,1,1,12,1810,#{n}"
  defp two(n), do: "+22,13,-1,0,0,0,230;T,22,2,13,1820,#{n}"
  defp both(n), do: one(n) <> ";" <> two(n)
  @clear "+1,12,-1,4,125000000,1200,300;T,1,1,12,82914,3"
  @next "+22,13,-1,4,125000000,1200,300;T,22,2,13,88210,3"
  @receipt "+1,12,-1,9,912,150,900;T,1,1,12,82914,3"
  @second "+22,13,-1,9,709,900,800;T,22,2,13,88210,3"
  @home "+1,12,-1,14,0,0,1500;T,1,1,12,82914,3"
  defp loaded do
    start() |> step(17, both(0)) |> step(18, both(1))
  end

  test "separate crews, one foreman transmitter, no orders for an absent crew" do
    line = start()
    assert line.runs == %{1 => {12, -1}, 22 => {13, -1}}
    [a, b] = line.traffic.air.pending
    assert a.finish == b.start
    rx = Radio.Receiver.tune(b.to, [a.channel])
    assert :overheard == Radio.receive_at(rx, a, a.finish)
    assert step(line, 1, both(0)) == line
    assert start(ready: fn n, _ -> n == 22 end).runs == %{22 => {12, -1}}
    l = step(line, 17, both(0))
    assert Enum.all?(l.traffic.jobs, fn {_, j} -> j.stage == :pickup end)
    assert length(l.traffic.air.history) == 6
  end

  test "an older single-bed pilot finishes and refuels before either new pickup" do
    line = start()

    w = %{
      line.works
      | stage: :installed,
        seq: 7,
        load: %Loom.TrussDispatch.Truss{serial: 7, pitch: 12, installed_at: 1}
    }

    line =
      Map.delete(
        %{
          line
          | works: w,
            steps: Map.put(line.steps, 12, 0),
            receipts: %{{12, -1} => 1},
            runs: %{1 => {12, -1}}
        },
        :traffic
      )

    pulse = "+1,12,-1,14,0,0,100;W,7,12,82914,3;D,2"
    held = step(line, 2, pulse, service: "V,12,8111,seeking,64000")
    refute held[:traffic]
    assert held.runs[1] == {12, -1}
    next = step(held, 3, pulse)
    assert next.traffic.jobs[1].load.serial == 8
    assert next.traffic.jobs[22].load.serial == 9
    assert next.runs[1] == {13, -1}
    assert next.runs[22] == {14, -1}
  end

  test "the second team has its own eight meters and cannot displace a live H02 visit" do
    alias Loom.{Argosy, Mass, RimVisit, Universe}
    w = %Universe{at: 100, argosy: Argosy.new(100), skiffs: []}
    packet = {List.duplicate(Mass.kg(23), 8), nil}
    {w, "V,13,8121,seeking,60000"} = RimVisit.step(w, {13, 16}, packet, 100)
    assert w.relief.bed == 16
    assert w.rim_drones[8121].duty == 37
    assert w.rim_drones[8111] == nil
    assert {w, :busy} == RimVisit.step(w, {12, 18}, packet, 101)
    assert {w, "V,13,8121,seeking,60000"} == RimVisit.step(w, {13, 16}, packet, 102)
    assert w.relief == RimVisit.restore(Jason.decode!(Jason.encode!(RimVisit.encode(w.relief))))
  end

  @tag :tmp_dir
  test "exclusive grant survives reboot, compact rows, double reporting and stale authority", %{
    tmp_dir: dir
  } do
    line = loaded() |> step(20, both(2)) |> step(26, both(2))
    assert line.traffic.crossing == 1
    assert line.traffic.jobs[22].stage == :waiting
    assert line.traffic.jobs[1].stage == :grant
    {line, v} = observe(line, 38, both(2))
    html = render_component(&LoomWeb.RingPanel.front/1, line: v, bay: 12, ring: nil)
    assert html =~ "7A reserved for truss 1"
    assert html =~ "Waiting for truss 1 to clear"
    path = Path.join(dir, "save")
    Flight.save(path, line)
    assert line == Flight.load(path)
    assert line.traffic.jobs[1].stage == :crossing
    assert step(line, 40, @clear, owner: :host) == line
    assert step(line, 40, @clear, order: "old") == line
    assert step(line, 40, @clear <> ";T,1,2,13,123,3") == line
    assert step(line, 40, String.replace(@clear, "125000000", "124999999")) == line
    assert step(line, 40, @next) == line
    assert step(line, 40, String.replace(@clear, "T,1,1", "T,1,2")) == line
    handed = step(line, 41, @clear)
    assert handed.traffic.crossing == 2
    assert handed.traffic.jobs[22].stage == :grant
    assert handed.traffic.jobs[1].stage == :outbound
    l = handed |> step(56, @clear) |> step(57, @next)
    assert is_nil(l.traffic.crossing)
    assert RingProduction.order(l) =~ "T,22,2,13,4"
    assert step(l, 58, @second) == l
    l = step(l, 59, @receipt)
    assert RingProduction.order(l) =~ "T,22,2,13,5"
    l = step(l, 60, @second)
    assert map_size(l.works.installed) == 2
    assert step(l, 61, @second) == l
    # A compact checkpoint for a local seam welder in lane 19 at pitch 12.
    assert l.runs[19] == {12, 0}
    assert step(l, 62, "BJ,C,0,9,0,0,0").receipts[{12, 0}] == 62
    assert step(l, 63, @home) == l
    assert step(l, 64, @home, service: {:settled, 13}) == l
    active = step(l, 65, @home, service: "V,12,8111,fueling,80000")
    assert active.runs[1] == {12, -1}
    next = step(active, 66, @home, service: {:settled, 12})
    assert next.runs[1] == {14, -1}
    assert next.traffic.jobs[1].load.serial == 3
    assert next.traffic.jobs[22] == l.traffic.jobs[22]
  end

  test "a faster second crew holds clear while the first is still loading" do
    l = loaded() |> step(20, two(2)) |> step(27, two(2))
    assert is_nil(l.traffic.crossing)
    assert l.traffic.jobs[22].stage == :waiting
    assert l.traffic.jobs[1].stage == :loaded
    l = l |> step(30, one(2)) |> step(36, both(2))
    assert l.traffic.crossing == 1
  end
end
