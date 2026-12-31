defmodule Loom.RingTest do
  use ExUnit.Case, async: true
  alias Loom.{Ring, RingHost, Mass, Vehicle, Radio}

  test "readback sends free drones to the rack without giving their pilot the load" do
    crew = Ring.for_pickup() |> Ring.start(0) |> Ring.advance(100)
    assert crew.crew.load == nil
    assert Ring.instruction(crew) == Ring.pickup(1)
    assert Ring.accept(crew, Ring.grant(1)) == crew
    assert Ring.secured(crew, Ring.grant(2)) == crew
    loaded = Ring.secured(crew, Ring.grant(1))
    assert loaded.crew.load == Ring.part()
    assert Ring.instruction(loaded) == Ring.grant(1)
    assert Ring.secured(loaded, Ring.grant(1)) == loaded
    assert loaded.installed == %{0 => "B1-0001"}
  end

  test "only eight unique seated locked shoes and a stationary rack permit lift" do
    id = RingHost.id()
    samples = Enum.map(0..7, fn pad -> "#{pad}/3/3500/0/0/-1400/0/0/0" end)
    packet = fn entries -> Enum.join(["9" | List.duplicate("12000", 8) ++ entries], "/") end

    entity = %{
      RingHost.initial(8000)
      | "fields" => %{"order" => Ring.pickup(1), "progress" => packet.(samples)}
    }

    d = %{entities: %{id => entity}, grants: %{id => %{seq: 1}}}

    event = %{
      "entity_id" => id,
      "at" => 8000,
      "name" => "secured",
      "args" => %{"visit" => Ring.pickup(1)}
    }

    assert {:patch, %{"order" => tag}, "secured"} = RingHost.report(d, event, :live)
    assert tag == "secured/" <> Ring.grant(1)

    for bad <-
          [tl(samples), samples ++ [hd(samples)], List.duplicate(hd(samples), 8)] ++
            Enum.map(
              [
                "2/2/3499/0/0/0/0/0/0",
                "2/3/3500/0/0/0/1/0/0",
                "2/3/3500/1200/1100/0/0/0/0",
                "2/3/3500/0/0/x/0/0/0"
              ],
              &List.replace_at(samples, 2, &1)
            ) do
      altered = put_in(d.entities[id]["fields"]["progress"], packet.(bad))
      assert {^altered, "hold"} = RingHost.report(altered, event, :live)
    end

    for bad <- [
          put_in(d.entities[id]["motion"]["p"], [60, -84, 8]),
          put_in(d.entities[id]["motion"]["v"], [0, 0, 1]),
          put_in(d.entities[id]["fields"]["order"], tag),
          put_in(d.entities[id]["motion"]["at"], 7000),
          %{d | grants: %{}}
        ] do
      assert {^bad, "hold"} = RingHost.report(bad, event, :live)
    end

    assert {^d, "hold"} = RingHost.report(d, event, :reconcile)
  end

  test "a completed local call informs a crew. A hidden award does not" do
    s = Ring.start(Ring.new(), 100)
    r = s.pending
    assert Ring.hear(s.crew, r, r.finish - 1) == :silent

    for hidden <- [nil, 2] do
      other = %{s | award: hidden}
      assert Ring.hear(other.crew, r, r.finish) == :offer
    end

    assert Ring.hear(%{s.crew | radio: Radio.Receiver.tune(1, [Radio.calls()])}, r, 200) ==
             :silent

    assert Ring.hear(s.crew, %{r | listeners: []}, 200) == :silent
    assert Ring.hear(s.crew, %{r | kind: :grant, to: 2}, 200) == :overheard
    assert Ring.hear(%{s.crew | commitment: "other"}, r, 200) == :decline

    assert Ring.hear(%{s.crew | members: Map.delete(s.crew.members, "r8-dt-1")}, r, 200) ==
             :decline
  end

  test "an unavailable crew leaves an open job. Its decision changes as its local gauge crosses reserve" do
    s = Ring.new()

    for {grams, expected} <- [{40_000, "waiting"}, {40_001, Ring.grant(1)}] do
      s = update_in(s.crew.members["r8-dt-3"], &Vehicle.with_fuel(&1, Mass.grams(grams)))
      result = Ring.start(s, 1) |> Ring.advance(100)
      assert Ring.instruction(result) == expected
      assert result.installed == %{0 => "B1-0001"}
    end
  end

  test "one offer wins, a second cannot displace it and neither grant nor partial readback starts a lift" do
    s = Ring.start(Ring.new(), 0)
    s = Ring.advance(s, s.pending.finish)
    offer = s.pending
    reserved = Ring.advance(s, offer.finish)
    assert reserved.award == 1
    assert Ring.instruction(reserved) == "waiting"
    reply = Ring.advance(reserved, reserved.pending.finish)
    assert reply.pending.kind == :readback
    assert Ring.instruction(Ring.advance(reply, reply.pending.finish - 1)) == "waiting"
    ready = Ring.advance(reply, reply.pending.finish)
    assert Ring.instruction(ready) == Ring.grant(1)
    assert Ring.award(ready, %{offer | from: 2}, 100) == ready
    assert Ring.accept(ready, Ring.grant(2)) == ready
    joined = Ring.accept(ready, Ring.grant(1))
    assert joined.installed == %{0 => "B1-0001", 1 => Ring.part()}
    assert Ring.accept(joined, Ring.grant(1)) == joined
    assert Ring.start(joined, 200) == joined
  end

  test "losing availability during a grant or readback releases the award only after the refusal is heard" do
    request = Ring.start(Ring.new(), 0)
    offer = Ring.advance(request, request.pending.finish)
    grant = Ring.advance(offer, offer.pending.finish)

    for s <- [grant, Ring.advance(grant, grant.pending.finish)] do
      busy = put_in(s.crew.commitment, "other")
      refusing = Ring.advance(busy, busy.pending.finish)
      assert refusing.award == 1
      assert refusing.pending.kind == :decline
      open = Ring.advance(refusing, refusing.pending.finish)
      assert open.award == nil
      assert open.crew.commitment == "other"
      assert Ring.instruction(open) == "waiting"
    end
  end

  test "a crew is committed until installation and all eight have withdrawn and stopped" do
    s = Ring.start(Ring.new(), 0) |> Ring.advance(100)
    assert Ring.clear(s) == s
    joined = Ring.accept(s, Ring.grant(1))
    assert joined.crew.load == Ring.part()

    sample = fn last ->
      Enum.join(
        ["7" | List.duplicate("15000", 8) ++ List.duplicate("12000000/0", 7) ++ [last]],
        "/"
      )
    end

    progress = sample.("12000000/0")
    assert RingHost.withdrawal(progress) == List.duplicate(12.0, 8)

    for last <- ["12000000", "12000000/-1001", "11964999/0", "invalid/0"] do
      refute RingHost.withdrawal(sample.(last))
    end

    refute RingHost.withdrawal(String.replace(progress, "15000", "bad"))
    refute RingHost.withdrawal(String.replace_prefix(progress, "7/", "6/"))
    released = Ring.clear(joined)
    assert released.crew.load == nil and released.crew.commitment == nil
    assert Ring.clear(released) == released
  end

  test "a restored cumulative burn cannot double bill or replenish any drone" do
    {"6", values} = RingHost.meters("6/1000/2000/3000/4000/5000/6000/7000/8000")
    s = Ring.meter(Ring.new(), values)
    assert Ring.meter(s, values) == s
    assert Ring.meter(s, List.duplicate(Mass.grams(0), 8)) == s

    for i <- 1..8 do
      assert Vehicle.fuel(s.crew.members["r8-dt-#{i}"]) == Mass.kg(110 - i)
    end

    assert :invalid == RingHost.meters("6/0/0/0/0/0/0/0/110001")
  end

  test "only fresh aligned latched evidence from the granted body can produce an atomic installation" do
    id = RingHost.id()
    m = %{RingHost.initial(8000)["motion"] | "p" => RingHost.seat(), "q" => RingHost.rotation()}

    e = %{
      RingHost.initial(8000)
      | "motion" => m,
        "fields" => %{"order" => Ring.grant(1), "progress" => "5/1/2/3/4/5/6/7/8"}
    }

    d = %{entities: %{id => e}, grants: %{id => %{seq: 2}}}

    ev = %{
      "name" => "latched",
      "at" => 8000,
      "entity_id" => id,
      "args" => %{"visit" => Ring.grant(1)}
    }

    assert {:patch, %{"order" => order}, "installed"} = RingHost.report(d, ev, :live)
    assert order == "installed/" <> Ring.grant(1)
    assert {^d, "hold"} = RingHost.report(d, ev, :reconcile)

    for bad <- [
          put_in(d.entities[id]["motion"]["p"], [63.387, 0, -0.066]),
          put_in(d.entities[id]["motion"]["v"], [0.1, 0, 0]),
          put_in(d.entities[id]["motion"]["q"], [0, 0, 0, 1]),
          put_in(d.entities[id]["fields"]["order"], order),
          put_in(d.entities[id]["fields"]["progress"], "4/1/2/3/4/5/6/7/8"),
          put_in(d.entities[id]["fields"]["progress"], "5/0/0/0/0/0/0/0/0"),
          put_in(d.entities[id]["motion"]["at"], 6000),
          %{d | grants: %{}}
        ] do
      assert {^bad, "hold"} = RingHost.report(bad, ev, :live)
    end
  end
end
