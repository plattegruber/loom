defmodule Loom.TrussDispatchTest do
  use ExUnit.Case, async: true
  alias Loom.{RingProduction, RingLine, Radio, Flight}

  defp start do
    %{first: 12, runs: %{}, steps: Map.new(12..36, &{&1, -1}), receipts: %{}, held: %{}}
  end

  defp step(l, seconds, proof, opts \\ []) do
    id = RingLine.id()

    fields = %{
      "order" => Keyword.get(opts, :order, RingProduction.order(l)),
      "progress" => "F2|" <> proof
    }

    s = %{
      at: seconds * 1000,
      owners: %{id => Keyword.get(opts, :owner, :physics)},
      entities: %{id => %{"fields" => fields}}
    }

    {next, _} = RingProduction.observe(l, s, nil, fn _ -> Keyword.get(opts, :ready, true) end)
    next
  end

  @pulse "W,0,0,0,0"
  @touch "+1,12,-1,0,0,0,125;W,1,12,940,1"
  @hold "+1,12,-1,0,0,0,8500;W,1,12,18000,2"
  @out "+1,12,-1,4,150000000,50000,9500;W,1,12,31000,3"
  @receipt "+1,12,-1,9,20,34,12000;W,1,12,31000,3"

  test "a missing crew, an offline pilot or a stale order cannot commission a truss" do
    l = step(start(), 1, @pulse, ready: false)
    assert l.works.stage == :idle
    assert step(l, 4, @pulse, owner: :host) == l
    assert step(l, 4, @pulse, order: "old") == l
    assert step(l, 5, @pulse).works.stage == :request
  end

  test "a call addressed elsewhere or on the wrong channel cannot authorize movement" do
    l = step(start(), 100, @pulse)
    [tx] = l.works.air.pending

    for invalid <- [%{tx | to: 7102}, %{tx | channel: Radio.tower()}, %{tx | from: 7103}] do
      altered = put_in(l.works.air.pending, [invalid])
      assert step(altered, 125, @touch) == altered
    end
  end

  test "a transmitter queues its words and a second station can speak independently" do
    channel = Radio.Frequency.khz(407_125)
    a = Radio.Receiver.tune(1, [channel])
    b = Radio.Receiver.tune(2, [channel])

    air =
      Radio.survey(%Radio{}, %{1 => [0, 0, 0], 2 => [1_000_000, 0, 0]})
      |> Radio.call(a, 2, channel, 1, :offer, "First request", 0)
      |> Radio.call(a, 2, channel, 2, :offer, "Second request", 0)
      |> Radio.call(b, 1, channel, 3, :offer, "Third request", 0)

    [one, two, three] = air.pending
    assert two.start == one.finish
    assert three.start == one.start
    assert {_, [^one, ^three], %{pending: [^two]}} = Radio.take_due(air, one.finish)
  end

  test "Mission Control renders the physical job and a partial transmission during clearance" do
    import Phoenix.LiveViewTest

    line =
      start() |> step(100, @pulse) |> step(125, @touch) |> step(126, @touch) |> step(130, @hold)

    [ask] = line.works.air.pending
    id = RingLine.id()
    fields = %{"order" => RingProduction.order(line), "progress" => "F2|" <> @hold}

    status = %{
      at: (ask.finish + 1) * 1000,
      owners: %{id => :physics},
      entities: %{id => %{"fields" => fields}}
    }

    {_, view} = RingProduction.observe(line, status)
    html = render_component(&LoomWeb.RingPanel.front/1, line: view, bay: 12, ring: nil)
    assert html =~ "7A reserved"
    assert html =~ "Truss 1"
    assert html =~ "7A control"
    assert html =~ "…"
    refute html =~ "Cleared outbound."
  end

  @tag :tmp_dir
  test "speech, grip, exclusive crossing, restart, measured fit and one durable identity", %{
    tmp_dir: dir
  } do
    l = step(start(), 100, @pulse)
    assert l.runs[1] == {12, -1}
    [tx] = l.works.air.pending

    assert :speaking ==
             Radio.receive_at(Radio.Receiver.tune(7101, [tx.channel]), tx, tx.finish - 1)

    assert :overheard == Radio.receive_at(Radio.Receiver.tune(7102, [tx.channel]), tx, tx.finish)
    assert step(l, tx.finish - 1, @touch) == l
    assert step(l, tx.finish, @touch).works.stage == :offer
    l = step(l, 125, @touch)
    assert l.works.stage == :pickup
    assert step(l, 126, @receipt) == l
    l = step(l, 126, @touch)
    assert l.works.stage == :loaded
    l = step(l, 130, @hold)
    assert l.works.stage == :asking
    [ask] = l.works.air.pending
    l = step(l, ask.finish, @hold)
    assert l.works.crossing == 1 and l.works.stage == :grant
    path = Path.join(dir, "foreman")
    Flight.save(path, l)
    saved = Flight.load(path)
    assert saved == l
    assert step(saved, 300, @out, owner: :host) == saved
    l = step(saved, 301, @hold)
    assert l.works.stage == :crossing and l.works.crossing == 1
    assert step(l, 302, String.replace(@out, "W,1", "W,2")) == l
    assert step(l, 302, @out <> ";W,2,12,31000,3") == l
    assert step(l, 302, String.replace(@out, "150000000", "124999999")) == l
    l = step(l, 303, @out)
    assert is_nil(l.works.crossing)
    assert step(l, 304, String.replace(@receipt, "9,20", "9,1600")) == l
    assert step(l, 304, "+1,12,-1,9,20,34,12000") == l
    l = step(l, 305, @receipt)
    assert %{1 => %{pitch: 12, installed_at: 305}} = l.works.installed
    assert l.receipts[{12, -1}] == 305
    assert step(l, 310, @receipt) == l
    l = step(l, 315, "+1,12,-1,14,0,0,16000;W,1,12,31000,3")
    assert l.works.load.serial == 2 and l.works.load.pitch == 13
    assert step(l, 340, @receipt) == l
    assert map_size(l.works.installed) == 1
  end
end
