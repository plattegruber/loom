defmodule Loom.MagnetWorksTest do
  use ExUnit.Case, async: true
  import Phoenix.LiveViewTest
  alias Loom.{Flight, RingLine, RingProduction}

  defp observe(line, t, row, owner) do
    id = RingLine.id()

    status = %{
      at: t * 1000,
      owners: %{id => owner},
      entities: %{
        id => %{
          "fields" => %{"order" => RingProduction.order(line), "progress" => "F2|D,6;D,2;" <> row}
        }
      }
    }

    RingProduction.observe(line, status)
  end

  defp step(line, t, row), do: elem(observe(line, t, row, :physics), 0)

  defp start do
    line = %{first: 12, runs: %{}, steps: Map.new(12..36, &{&1, -1}), receipts: %{}, held: %{}}
    step(line, 0, "W,0,0,0,0")
  end

  @tag :tmp_dir
  test "the readback leases one lane, the saddle, magnet and pins have separate receipts", %{
    tmp_dir: dir
  } do
    l = start()
    # Two already supported pitches, one trailing saddle to finish.
    l = %{l | steps: l.steps |> Map.put(18, 4) |> Map.put(19, 4)} |> step(1, "")
    assert l.runs[4] == {18, 4}
    l = step(l, 2, "+4,18,4,9,750,90,400")
    assert l.magnets.packs[18].source == :receipt
    assert l.runs[3] == nil
    # The foreman is still speaking to the truss beds.
    request = List.last(l.traffic.air.pending)
    assert request.kind == :magnet_request
    assert request.start > 2
    l = step(l, request.finish, "+4,18,4,14,0,0,1050")
    assert l.magnets.packs[18].stage == :magnet_offer
    l = step(l, request.finish + 1, "+4,19,4,9,750,90,400")
    assert l.runs[3] == nil
    path = Path.join(dir, "book")
    Flight.save(path, l)
    assert Flight.load(path) == l
    {l, view} = observe(l, 100, "+3,18,5,9,0,0,800", :host)
    assert l.runs[3] == nil
    assert view.magnets.waiting == [43]
    {l, view} = observe(l, 101, "+3,18,5,9,0,0,800", :physics)
    assert l.runs[3] == {18, 5}
    assert l.receipts[{18, 5}] == nil
    assert Enum.count(l.traffic.air.history, &(&1.ref == 42)) == 3
    html = render_component(&LoomWeb.RingPanel.front/1, line: view, bay: 18, ring: nil)
    assert html =~ "Magnet M8-42"
    assert html =~ "Saddles ready at 43"
    assert l == step(l, 102, "+3,19,5,9,0,0,999")
    assert l == step(l, 103, "+3,18,5,9,1501,0,999")
    l = step(l, 104, "+3,18,5,9,911,0,999")
    assert l.magnets.packs[18].seated_at == 104
    assert l.magnets.awaiting == [18]
    assert l.magnets.packs[18].secured_at == nil
    assert l.runs[21] == {18, 6}
    l = step(l, 105, "+3,18,5,14,0,0,1333")
    assert l.magnets.packs[18].home_at == 105
    l = step(l, 106, "+21,18,6,9,0,0,0")
    assert l.magnets.packs[18].secured_at == 106
    assert l.magnets.awaiting == []
    assert l.magnets.active == 19
    assert l.runs[3] == nil
    assert step(l, 126, "").runs[3] == {19, 5}
  end

  @tag :tmp_dir
  test "top entry holds across reload and cannot refuel before its own pins lock", %{tmp_dir: dir} do
    line = start()
    line = %{line | steps: Map.put(line.steps, 18, 5)} |> step(1, "") |> step(100, "")
    assert line.runs[3] == {18, 5}
    seat = "D,8;+3,18,5,9,711,-870,1024"
    {offline, _} = observe(line, 101, seat, :host)
    refute offline[:top_entry]
    refute step(line, 101, "D,8;+3,19,5,9,711,-870,1024")[:top_entry]
    {held, view} = observe(line, 102, seat, :physics)
    assert held.magnets.packs[18].stage == :holding

    assert render_component(&LoomWeb.RingPanel.front/1, line: view, bay: 18, ring: nil) =~
             "until the pins lock"

    path = Path.join(dir, "hold")
    Flight.save(path, held)
    held = Flight.load(path)
    home = "+3,18,5,14,0,0,1580"
    assert Loom.MagnetWorks.home_reports(held, home) == []
    held = step(held, 103, home <> ";+21,19,6,9,0,0,5")
    assert held.runs[3] == {18, 5}
    assert held.magnets.packs[18].stage == :holding
    released = step(held, 104, "+21,18,6,9,0,0,5")
    assert released.magnets.packs[18].stage == :returning
    assert released.magnets.packs[18].secured_at == 104
    assert Loom.MagnetWorks.home_reports(released, home) == [{18, {:magnet, 1}}]
    assert step(released, 105, home).magnets.packs[18].home_at == 105
  end

  test "a carrier inherited in flight keeps its order, no invented radio calls or saddle receipt" do
    l = Map.delete(start(), :magnets)
    l = %{l | steps: Map.put(l.steps, 18, 5), runs: Map.put(l.runs, 3, {18, 5})}
    updated = step(l, 1, "+3,18,5,4,210000,0,24")
    assert updated.traffic.air == l.traffic.air
    assert updated.magnets.packs[18].source == :inherited
    assert updated.runs[3] == {18, 5}
    assert updated.receipts == %{}
    updated = step(updated, 2, "+3,18,5,9,0,0,999")
    updated = step(updated, 3, "+21,18,6,9,0,0,0")
    assert updated.magnets.packs[18].secured_at == 3
    assert updated.magnets.packs[18].home_at == nil
    assert step(updated, 4, "+3,18,5,14,0,0,1111").magnets.packs[18].home_at == 4
  end

  @tag :tmp_dir
  test "one bay, two carriers, one H02 route and two independent settlements", %{tmp_dir: dir} do
    alias Loom.{Universe, Argosy, Mass, RimDrone, RimVisit, Vehicle, Snapshot, MagnetWorks}

    drones =
      Map.new(1..8, fn n ->
        {8170 + n, RimDrone.new(7, n, Mass.kg(if(n == 1, do: 74, else: 110)))}
      end)

    w = %Universe{at: 100, argosy: Argosy.new(100), skiffs: [], rim_drones: drones}
    loads = List.duplicate(Mass.kg(16), 8)
    magnet = {12, {:magnet, 1}, {loads, nil}}
    truss = {12, 18, {List.duplicate(Mass.kg(25), 8), nil}}
    {w, {:accounted, [], tag}} = RimVisit.arrivals(w, [magnet, truss], 100)
    assert w.relief.active == 8111
    assert w.rim_drones[8171].state == :seeking
    assert Vehicle.fuel(w.rim_drones[8171].vehicle) == Mass.kg(58)
    assert {w, {:accounted, [], tag}} == RimVisit.arrivals(w, [truss, magnet], 101)
    rows = %{3 => {12, 5, 14, 0, 0, 128_000}}
    line = %{runs: %{3 => {12, 5}}, magnet_meters: true}
    assert MagnetWorks.gate(line, rows, "", {:accounted, [12], nil}) == %{}
    assert MagnetWorks.gate(line, rows, "", {:accounted, [{:magnet, 12}], nil}) == rows
    assert MagnetWorks.gate(line, rows, "", nil) == %{}
    {w, {:accounted, [], _}} = RimVisit.arrivals(%{w | relief: nil}, [magnet], 101)
    assert w.relief.active == 8171
    path = Path.join(dir, "holding")
    Snapshot.save!(path, w)
    w = Snapshot.load!(path, 101)
    assert w.relief.bed == {:magnet, 1}
    assert w.rim_drones[8171].duty == 1
    assert Vehicle.fuel(w.rim_drones[8171].vehicle) == Mass.kg(58)
    assert w.relief.active == 8171
    l = start()
    {_, view} = observe(l, 3, "", :physics)
    html = render_component(&LoomWeb.RingPanel.front/1, line: view, bay: 12, ring: nil, world: w)
    assert html =~ "4 waiting at home"
    assert html =~ "tender-estimate"
    assert html =~ "Bed 18"
    assert html =~ "4 drones"
    assert html =~ "30 kg"
    assert html =~ "0 at H02"
    assert html =~ "8171"
  end

  test "all 56 meters fit with every pilot, the H02 checkpoint and the new station marker" do
    alias Loom.{YardPacket, RimVisit, Mass}
    c = "C10a0B0DurpzdW99y00iEq;"
    x = "X10a01KFY34qM4qM4qM4qM6FB6FC6FY6FZ;"
    y = "Y0a" <> String.duplicate("001", 8) <> ";"
    # Generous upper bounds on all fields, including a leg snapshot.
    r =
      "R,2000,8178,16,110000,-999999999,-999999999,-999999999,10000,1000000,1000,14000:29000:2/16/999999999999/-999999999/3141592654/-999999999/110000000"

    wire = "F2|D,6;D,7;D,8;" <> String.duplicate(c, 27) <> String.duplicate(x, 6) <> y <> r
    assert byte_size(wire) <= 1024
    text = YardPacket.expand(wire)
    assert String.contains?(text, "N,12,1,1,1,1,1,1,1,1")
    assert RimVisit.evidence(text, 12, {:magnet, 1}) == {List.duplicate(Mass.grams(1), 8), nil}
    assert RimVisit.evidence(text, 12) == nil
    assert YardPacket.expand("F2|D,6;Y0a000") == nil
  end

  test "each returning pilot needs its own OT_pack mount, and the next bay can be earlier" do
    alias Loom.{Universe, Argosy, Mass, RimDrone, RimVisit, Vehicle}

    for j <- 0..7 do
      id = 8171 + j

      roster =
        Map.new(1..8, fn n ->
          {8170 + n, RimDrone.new(7, n, Mass.kg(110))}
        end)

      d = %{roster[id] | state: :returning, requested_at: 12, duty: 1}
      r = %RimVisit{pitch: 16, bed: {:magnet, 1}, active: id}

      w = %Universe{
        at: 100,
        argosy: Argosy.new(100),
        skiffs: [],
        rim_drones: Map.put(roster, id, d),
        relief: r
      }

      pos = [
        Enum.at([-3109, -3109, -3091, -3091], rem(j, 4)),
        if(j < 4, do: -126_164.454, else: -126_159.104),
        if(rem(j, 2) == 0, do: -30179.478, else: -30168.478)
      ]

      loads = List.duplicate(Mass.kg(16), 8)
      pilot = %{id: id, leg: 16, burn: 0, speed: 1, pos: pos}
      stop = fn sample -> RimVisit.step(w, {16, {:magnet, 1}}, {loads, sample}, 100) end
      assert {^w, _} = stop.(%{pilot | speed: 2})
      assert {^w, _} = stop.(%{pilot | pos: List.update_at(pos, 0, &(&1 + 0.04))})
      assert {^w, _} = stop.(%{pilot | id: 8111})
      {back, nil} = stop.(pilot)
      assert back.relief.visits == 1
      assert back.rim_drones[id].state == :ready
      {charged, nil} = RimVisit.step(back, {12, {:magnet, 2}}, {loads, nil}, 101)
      assert charged.rim_drones[id].duty == 2
      assert Vehicle.fuel(charged.rim_drones[id].vehicle) == Mass.kg(94)
      assert {^charged, nil} = RimVisit.step(charged, {12, {:magnet, 2}}, {loads, nil}, 102)
    end
  end
end
