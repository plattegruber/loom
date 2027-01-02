defmodule Loom.FuelNetTest do
  use ExUnit.Case, async: true
  alias Loom.{FuelNet, Mass, RimDrone, Vehicle}

  defp pilot(kg \\ 60) do
    d = RimDrone.new(1, 1, Mass.kg(kg))

    if d.state == :seeking do
      d
    else
      {:ok, low} = RimDrone.consider(d, Mass.kg(30))
      low
    end
  end

  defp supply(id, kg, distance, wait \\ 0, hold \\ 86_400),
    do: %{id: id, available: Mass.kg(kg), distance_m: distance, wait_s: wait, hold_s: hold}

  defp stations, do: [supply(0, 2000, 145_068), supply(1, 200, 320), supply(2, 80, 960)]
  defp begin_call, do: FuelNet.start(FuelNet.new(), 8111, 100)
  defp next_at(net), do: Enum.min(Enum.map(net.air.pending, & &1.finish))

  defp reboot(net),
    do: net |> FuelNet.encode() |> Jason.encode!() |> Jason.decode!() |> FuelNet.restore()

  test "a reply is sampled at the provider and only the finished sentence informs the pilot" do
    d = pilot()
    initial = begin_call()
    [argosy, keel, fork] = initial.air.pending
    assert argosy.finish == keel.start and keel.finish == fork.start
    queued = FuelNet.advance(initial, keel.finish, d, stations())
    reply = Enum.find(queued.air.pending, &(&1.from == 1))
    before = FuelNet.advance(queued, reply.finish - 1, d, stations())
    refute before.offers[1]
    refute Enum.any?(FuelNet.report(before, reply.finish - 1).offers, &(&1.id == 1))
    heard = FuelNet.advance(before, reply.finish, d, [])
    assert heard.offers[1].available == Mass.kg(200)
    assert heard.offers[1].heard_at == reply.finish
    assert heard.phase == :listening
    assert is_nil(heard.choice)
    # An unheard change at any provider cannot affect selection.
    at = next_at(heard)
    choice = FuelNet.advance(heard, at, d, stations())
    assert choice == FuelNet.advance(heard, at, d, [])
    assert choice.selected == 1 and is_nil(choice.choice)
    assert [%{kind: :request, to: 1}] = choice.air.pending
    assert Vehicle.fuel(d.vehicle) == Mass.kg(60)
  end

  test "the selected provider rechecks its supply and the drone hears the refusal before retrying" do
    d = pilot()

    picked =
      Enum.find_value(100..140, fn t ->
        net = FuelNet.advance(begin_call(), t, d, stations())
        if net.phase == :requesting, do: net
      end)

    empty = [supply(1, 0, 320) | Enum.reject(stations(), &(&1.id == 1))]
    refused = FuelNet.advance(picked, next_at(picked), d, empty)
    assert [%{kind: :decline}] = refused.air.pending
    assert refused.offers[1].status == :usable
    waiting = FuelNet.advance(reboot(refused), next_at(refused), d, empty)
    assert waiting.reason == :declined and waiting.offers[1].status == :declined
    assert is_nil(waiting.choice)
    retry = FuelNet.advance(reboot(waiting), waiting.retry_at, d, empty)
    assert retry.ref == picked.ref + 1 and retry.offers == %{}
    assert FuelNet.advance(retry, waiting.retry_at + 50, d, empty).choice == 2
  end

  test "readback gates departure and the exchange survives a restart at every second" do
    d = pilot()
    final = FuelNet.advance(begin_call(), 160, d, stations())
    assert final.choice == 1

    assert [%{kind: :readback, finish: end_at}, %{kind: :grant}, %{kind: :request} | _] =
             final.air.history

    assert Enum.count(final.air.history, &(&1.kind == :request)) == 1

    for t <- 100..end_at do
      net = FuelNet.advance(begin_call(), t, d, stations())
      assert net == reboot(net)
      assert is_nil(net.choice) == t < end_at
      assert FuelNet.advance(reboot(net), 160, d, stations()) == final
    end

    assert FuelNet.advance(final, 180, d, []) == final
    assert reboot(FuelNet.new()) == FuelNet.restore(nil)
  end

  test "queue clearing during transit is counted once, with coupling, pumping and release" do
    run = fn wait ->
      FuelNet.advance(begin_call(), 150, pilot(), [supply(1, 80, 195, wait)])
    end

    a = run.(0)
    assert a.offers[1].ready_at == run.(90).offers[1].ready_at
    assert a.offers[1].ready_at == hd(a.air.history).finish + 2 * 100 + 20 + 32 + 20
    assert run.(400).offers[1].ready_at == a.offers[1].at + 400 + 20 + 32 + 20 + 100
    assert a.offers[1].remaining == Mass.kg(96)
    assert a.offers[1].amount == Mass.kg(64)
  end

  test "unknown return, inadequate hold and one gram short give no usable offer" do
    quotes = [
      supply(0, 2000, 145_068, :unknown),
      supply(1, 37.999, 320),
      supply(2, 80, 320, 0, 90)
    ]

    held = FuelNet.advance(begin_call(), 150, pilot(), quotes)
    assert held.phase == :waiting
    assert held.offers[0].status == :unknown_wait
    assert held.offers[1].status == :short_supply
    assert held.offers[2].status == :expired
    assert is_nil(held.choice)
    ok = FuelNet.advance(begin_call(), 150, pilot(), [supply(1, 38, 320)])
    assert ok.choice == 1 and ok.offers[1].remaining == Mass.kg(70)
  end

  test "a known short wait can win and H02 can beat a tanker on station" do
    quotes = [supply(0, 2000, 145_068), supply(1, 80, 320, 250), supply(2, 80, 960)]
    assert FuelNet.advance(begin_call(), 150, pilot(), quotes).choice == 1
    busy = [hd(quotes), supply(1, 120, 320, 95_000, 100_000)]
    chosen = FuelNet.advance(begin_call(), 150, pilot(), busy)
    assert chosen.choice == 0 and chosen.offers[0].remaining == Mass.kg(79.4)
    assert chosen.offers[1].status == :usable
    assert FuelNet.advance(begin_call(), 150, pilot(16), busy).choice == 1
    empty = FuelNet.advance(begin_call(), 150, pilot(0), [hd(quotes)])
    assert empty.choice == 0 and empty.reason == :emergency
  end

  test "a silent station has no offer and a long watch keeps bounded radio history" do
    waiting = FuelNet.advance(begin_call(), 150, pilot(), [])
    assert waiting.offers == %{} and waiting.reason == :no_usable_offer

    net =
      Enum.reduce(1..30, FuelNet.new(), fn n, net ->
        net |> FuelNet.start(8111, 100 * n) |> FuelNet.advance(100 * n + 60, pilot(), stations())
      end)

    assert net.ref == 30 and length(net.air.history) == 60
    assert reboot(net) == net
    assert map_size(net.offers) == 3 and net.in_flight == %{}
  end
end
