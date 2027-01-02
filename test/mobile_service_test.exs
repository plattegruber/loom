defmodule Loom.MobileServiceTest do
  use ExUnit.Case, async: true
  require Phoenix.LiveViewTest

  alias Loom.{
    Argosy,
    BerthRegister,
    FuelTank,
    Mass,
    MobileService,
    RimVisit,
    Snapshot,
    Tanker,
    Universe,
    Vehicle
  }

  defp world do
    w = %Universe{at: 100, argosy: Argosy.new(100), skiffs: []}
    MobileService.observe(w, "F2|D,6;D,7;B2")
  end

  defp grant(w) do
    {w, "V,3,8111,quoting,0"} = RimVisit.step(w, 3, {:handover, nil}, 100)
    assert w.fuel_net.offers == %{}
    assert w.rim_drones[8111].state == :seeking
    assert MobileService.order(w) =~ ";K,1,"
    refute MobileService.order(w) =~ ";U,"
    assert w == report(w, 0)
    {w, _} = RimVisit.step(w, 3, {:handover, nil}, 200)
    w
  end

  defp report(w, ms, opts \\ []) do
    k = Keyword.get(opts, :k, 1)
    ref = Keyword.get(opts, :ref, 1)
    burn = Keyword.get(opts, :burn, 14000)
    tip = Keyword.get(opts, :tip, 1)
    leg = Keyword.get(opts, :leg, 8)
    z = Keyword.get(opts, :z, -29_900_000)
    x = Keyword.get(opts, :x, -8_400_000)
    y = Keyword.get(opts, :y, -120_000_000)
    suffix = if k == 0, do: "", else: ",#{k},#{ref},#{ms}"
    msg = "M,3,legacy;R,3,8111,#{leg},#{burn},#{x},#{y},#{z},0,#{tip},1000,token" <> suffix
    {w, _} = RimVisit.step(w, 3, RimVisit.evidence(msg, 3), 100)
    w
  end

  defp empty(w, id) do
    s = w.tankers[id]

    put_in(
      w.tankers[id],
      Tanker.release(%{s | cargo: FuelTank.new(s.cargo.capacity, Mass.grams(0))})
    )
  end

  @tag :tmp_dir
  test "physical ticket gates transfer, each coupled second is paid once across restart", %{
    tmp_dir: dir
  } do
    w = grant(world())
    assert w.fuel_net.choice == 1
    assert MobileService.order(w) =~ ";U,8111,1,1"
    assert BerthRegister.customers(w) == []
    assert report(w, 0, k: 2) == w
    assert report(w, 0, k: 0) == w
    assert report(w, 0, ref: 2) == w
    assert report(w, 0, tip: 3).rim_drones[8111].state == :approaching
    assert report(w, 0, x: -8_400_010).rim_drones[8111].state == :approaching
    connected = report(w, 0)
    assert connected.rim_drones[8111].state == :fueling
    assert RimVisit.pump(connected, 500_000) == connected
    w = report(connected, 5900)
    assert w.tankers[1].cargo.remaining == Mass.kg(1990)
    assert Vehicle.fuel(w.rim_drones[8111].vehicle) == Mass.kg(56)
    assert w.argosy == connected.argosy
    path = Path.join(dir, "world.json")
    Snapshot.save!(path, w)
    restored = Snapshot.load!(path, 300)
    assert restored == w
    assert report(restored, 5900) == w
    assert report(restored, 2000) == w
    assert report(restored, 15000, ref: 2) == w
    assert report(restored, 15000, tip: 8) == w
    w = report(restored, 60000)
    assert w.tankers[1].cargo.remaining == Mass.kg(1936)
    assert Vehicle.fuel(w.rim_drones[8111].vehicle) == Mass.kg(110)
    assert w.rim_drones[8111].state == :departing
    assert report(w, 70000, leg: 11) == w
    assert report(w, 70000, leg: 11, z: -29_930_000).rim_drones[8111].state == :returning
  end

  test "no unearned loading at the outside hold and no phantom H02 customers" do
    w = empty(world(), 1)
    w = MobileService.observe(w, "B2;J,1,1,4,0,0,324098,0")
    assert w.tankers[1].leg == 4
    assert Vehicle.fuel(w.tankers[1].vehicle) == Mass.grams(3_675_902)
    assert MobileService.observe(w, "B2;J,1,1,4,0,0,324098,0") == w
    assert MobileService.observe(w, "B2;J,1,1,4,0,0,324099,1;J,1,1,2,0,0,324100,0") == w
    assert grant(w).fuel_net.choice == 2
    w = w |> empty(2) |> grant()
    assert w.fuel_net.choice == 0
    refute MobileService.order(w) =~ ";U,"
    assert BerthRegister.customers(w) == []
    assert w.rim_drones[8111].state == :seeking
  end

  test "a pilot already en route to H02 cannot be redirected by an upgrade" do
    old = %Universe{at: 100, argosy: Argosy.new(100), skiffs: []}
    {w, "V,3,8111,seeking,60000"} = RimVisit.step(old, 3, {:handover, nil}, 100)
    w = MobileService.observe(w, "B2")
    assert {^w, "V,3,8111,seeking,60000"} = RimVisit.step(w, 3, {:handover, nil}, 200)
    assert report(w, 0) == w
  end

  test "a full front fits the ActorSync field with two trips and a mobile checkpoint" do
    g = "GVe1_oG0QsmVVzE0OsF80UDyCW02SG3q90Fe3Qm7582GEZKfG__V4PJO1YxGEPEV4PJO16ZdU010000c9P_vG4"
    h = "H1000125NKg0YxW01ENh0"
    i = "I20001800000W0001dpk17FI00010Yi"

    head =
      "F2|D,6;D,7;D,8;B2;L1;" <>
        String.duplicate("C10a0B0DurpzdW99y00iEq;", 27) <>
        String.duplicate("X10a01KFY34qM4qM4qM4qM6FB6FC6FY6FZ;", 6) <>
        "Y0a" <> String.duplicate("001", 8) <> ";"

    packet = head <> h <> ";" <> i <> ";" <> g
    assert byte_size(packet) <= 1024
    decoded = Loom.YardPacket.expand(packet)
    assert decoded =~ "J,1,1,2,90000000,12000,321003,0"
    assert decoded =~ "J,2,1,8,0,0,425198,1,29650,0,1,2220"

    expected =
      "R,2000,8178,16,110000,-8400000,-120000000,-29900000,10000,1000000,1000,14000:29000:2/16/999999999999/-999999999/3141592654/-999999999/110000000"

    assert String.ends_with?(decoded, expected <> ",1,9999999,234500")
    assert String.ends_with?(Loom.YardPacket.expand(head <> binary_part(g, 0, 74)), expected)
    assert is_nil(Loom.YardPacket.expand(head <> "G!"))
  end

  test "the Ashgrove panel shows heard offers and the correct supplier during service" do
    w = world() |> grant() |> report(0)
    line = %{first: 12, runs: %{}, steps: Map.new(12..36, &{&1, -1}), receipts: %{}, held: %{}}
    status = %{at: 100_000, owners: %{}, entities: %{}}
    {_, view} = Loom.RingProduction.observe(line, status)

    html =
      Phoenix.LiveViewTest.render_component(&LoomWeb.RingPanel.front/1,
        line: view,
        bay: 12,
        ring: nil,
        world: w
      )

    assert html =~ "Taking fuel at Keel"
    assert html =~ "0 at H02"
    assert html =~ "Fork"
    assert html =~ "Estimated return"
    assert html =~ "Earliest estimated return"
    refute html =~ "tanker study"
  end
end
