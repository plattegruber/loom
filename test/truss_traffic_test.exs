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

  test "all six beds register on one band, with a distinct crew and one crossing" do
    base = start()
    {six, panel} = observe(base, 1, "D,6;D,2")
    lanes = Loom.TrussBeds.lanes()
    assert map_size(six.traffic.jobs) == 6
    assert Enum.map(panel.traffic.jobs, & &1.bed) == [18, 16, 14, 17, 15, 13]
    assert Enum.map(panel.traffic.jobs, & &1.pitch) == Enum.to_list(36..41)
    assert six.traffic.jobs[22] == base.traffic.jobs[22]
    assert six.traffic.jobs[1] == base.traffic.jobs[1]
    ids = Enum.flat_map(panel.traffic.jobs, &Loom.TrussBeds.ids(&1.bed))
    assert length(Enum.uniq(ids)) == 48
    assert length(Enum.uniq(Enum.map(six.traffic.air.pending, & &1.to))) == 6
    html = render_component(&LoomWeb.RingPanel.front/1, line: panel, bay: 12, ring: nil)
    assert html =~ "48 DT-01s"
    for b <- 13..18, do: assert(html =~ "Bed #{b} · Truss")

    sample = fn n ->
      Enum.map_join(Enum.reverse(lanes), ";", fn l ->
        j = six.traffic.jobs[l].load
        "+#{l},#{j.pitch},-1,0,0,0,200;T,#{l},#{j.serial},#{j.pitch},22000,#{n}"
      end)
    end

    queue =
      six
      |> step(60, sample.(0))
      |> step(61, sample.(1))
      |> step(62, sample.(2))
      |> step(78, sample.(2))
      |> step(92, sample.(2))

    assert queue.traffic.crossing == 1
    assert queue.traffic.jobs[1].stage == :crossing
    assert Enum.count(queue.traffic.jobs, fn {_, job} -> job.stage == :waiting end) == 5
    assert step(queue, 93, @clear).traffic.crossing == 2
  end

  test "sixth crew can work without another crew, but cannot claim someone else's relief" do
    line = step(start(ready: fn _, _ -> false end), 1, "D,6;D,2", ready: fn l, _ -> l == 26 end)
    assert line.runs == %{26 => {12, -1}}
    assert line.traffic.jobs[26].load.bed == 13
    alias Loom.{RimVisit, Mass, Universe, Argosy}
    w = %Universe{at: 100, argosy: Argosy.new(100), skiffs: []}

    for bed <- 13..18 do
      {landed, _} = RimVisit.step(w, {12, bed}, {List.duplicate(Mass.kg(25), 8), nil}, 100)
      assert landed.relief.active == Enum.at(Loom.TrussBeds.ids(bed), 0)
      data = RimVisit.encode(landed.relief) |> Jason.encode!() |> Jason.decode!()
      assert RimVisit.restore(data) == landed.relief
      other = if bed == 13, do: 14, else: 13
      assert_raise MatchError, fn -> RimVisit.restore(%{data | "bed" => other}) end
    end
  end

  test "bounded six-bed wire record restores Unreal micrometres, signed velocities and grams" do
    alias Loom.YardPacket
    # Captured on the six-way restart. The second row is the pickup and eight meters.
    bytes = "F2|D,6;C10a0B0DurpzdW99y00iEq;X10a01KFY34qM4qM4qN4qM6FB6FC6FY6FZ"
    full = YardPacket.expand(bytes)
    assert full =~ "+1,12,-1,11,14912274279,2400000,181172;T,1,1,12,82914,3;M,12,"
    {grams, nil} = Loom.RimVisit.evidence(full, 12)
    assert abs(Enum.sum(Enum.map(grams, &Loom.Mass.to_grams/1)) - 181_172) <= 4
    assert YardPacket.expand("F2|D,6;C101000000000V____0000") == "F2|D,6;+1,-23,-1,0,0,-1,0"
    assert YardPacket.expand(bytes <> ";X0") == nil
    assert YardPacket.expand(bytes <> ";C!!!!!!!!!!!!!!!!!!!!!") == nil
    c = "C10a0B0DurpzdW99y00iEq;"
    x = "X10a01KFY34qM4qM4qN4qM6FB6FC6FY6FZ;"

    wire =
      "F2|D,6;" <>
        String.duplicate(c, 27) <> String.duplicate(x, 6) <> "R," <> String.duplicate("0", 184)

    assert byte_size(wire) == 1024
    assert is_binary(YardPacket.expand(wire))
    assert is_nil(YardPacket.expand(wire <> "0"))
  end

  test "healthy crew checks in and is charged once while another bed owns H02" do
    alias Loom.{RimVisit, Mass, Universe, Argosy, Vehicle, TrussBeds}
    ready = Map.new(1..8, fn j -> {8110 + j, Loom.RimDrone.new(1, j, Mass.kg(110))} end)
    w = %Universe{at: 100, argosy: Argosy.new(100), skiffs: [], rim_drones: ready}
    loads = {List.duplicate(Mass.kg(25), 8), nil}
    arrivals = [{13, 13, loads}, {14, 18, loads}, {15, 16, loads}]
    {world, {:accounted, [14], tag}} = RimVisit.arrivals(w, arrivals, 100)
    assert tag == "V,13,8161,seeking,58000"
    assert world.relief.active == 8161
    assert Vehicle.fuel(world.rim_drones[8111].vehicle) == Mass.kg(85)
    assert world.rim_drones[8121].state == :seeking
    assert Vehicle.fuel(world.rim_drones[8121].vehicle) == Mass.kg(58)

    assert {world, {:accounted, [14], tag}} ==
             RimVisit.arrivals(world, Enum.reverse(arrivals), 101)

    assert TrussBeds.allowance(14) == Mass.kg(34)
    assert TrussBeds.allowance(13) == Mass.kg(30)
  end
end
