defmodule Loom.BeamTest do
  use ExUnit.Case, async: true
  alias Loom.{Beam, Return}

  setup do
    job = %{"step" => "ready", "remaining" => 0}
    slot = %{"visit" => "D07-0001", "reserved" => false, "service" => job}

    w =
      Loom.Universe.new(0)
      |> put_in([Access.key(:argosy), Access.key(:stern)], slot)
      |> put_in([Access.key(:argosy), Access.key(:raw_ice)], %{
        "ICE-0001" => %{"mass_kg" => 90000}
      })

    t = %{
      visit: slot["visit"],
      accepted: true,
      service: "ready",
      ice: %{id: "ICE-0001", mass_kg: 90000},
      fuel: 15645,
      mass: 65645,
      speed: 0.0,
      beam: nil,
      q: [0, 0, 0, 1],
      at: 1000,
      position: [75, 340, 55],
      velocity: [0, 0, 0]
    }

    %{w: w, t: t}
  end

  test "no departure without ice receipt, authority and service", %{t: t, w: w} do
    assert Beam.observe(w, t, :host, 1) == w
    assert Beam.observe(w, t, :physics, 9) == w
    assert Beam.observe(put_in(w.argosy.raw_ice, %{}), t, :physics, 1).expedition == %{}
    assert Beam.observe(put_in(w.argosy.stern, nil), t, :physics, 1).expedition == %{}
    assert Beam.observe(w, %{t | service: "waiting"}, :physics, 1) == w
  end

  test "orientation, optical alignment, budget and physical departure are separate gates", %{
    t: t,
    w: w
  } do
    w = Beam.observe(w, t, :physics, 1)
    assert w.expedition["step"] == "cross"
    t = %{t | position: [335, 340, 135], beam: %{step: "cross"}}
    w = Beam.observe(w, t, :physics, 1)
    assert w.expedition["step"] == "run"
    t = %{t | position: [335, -8200, 135], velocity: [0, -26, 0], speed: 26, beam: %{step: "run"}}
    w = Beam.observe(w, t, :physics, 1)
    assert w.expedition["step"] == "open"
    t = %{t | beam: %{step: "open", locked: true, sail: 1.0}}
    assert Beam.observe(w, t, :physics, 1) == w
    r = :math.sqrt(0.5)
    t = %{t | q: [r, 0, 0, r]}
    assert Beam.observe(w, put_in(t.beam.locked, false), :physics, 1) == w
    w = Beam.observe(w, t, :physics, 1)
    assert w.expedition["step"] == "light"
    t = %{t | beam: %{step: "light", seconds: 300, energy: 897_000, impulse: 5_600_000, power: 0}}

    for b <- [
          %{t.beam | seconds: 299},
          %{t.beam | energy: 900_001},
          %{t.beam | impulse: 6_100_000}
        ] do
      assert Beam.observe(w, %{t | beam: b}, :physics, 1) == w
    end

    w = Beam.observe(w, t, :physics, 1)
    assert w.expedition["step"] == "coast"
    t = %{t | beam: %{t.beam | step: "coast"}, at: 12000, position: [335, -64000, 135]}
    first = Beam.observe(w, t, :physics, 12)
    assert Beam.observe(first, t, :host, 13) == w
    assert Beam.observe(first, %{t | velocity: [0, 1, 0]}, :physics, 12) == w
    assert Beam.observe(first, %{t | at: 21000}, :physics, 21).expedition["step"] == "coast"

    w =
      Enum.reduce(13..20, first, fn s, acc ->
        Beam.observe(acc, %{t | at: s * 1000}, :physics, s)
      end)

    assert w.expedition["step"] == "handoff"
    t = %{t | beam: %{t.beam | step: "handoff"}, at: 20000}
    assert Beam.observe(w, t, :physics, 20) == w
    away = Beam.observe(w, t, :host, 20)
    assert Loom.Service.customer(away) == []
    assert away.expedition["closed"] == 1
    assert away.expedition["spent"] == 897_000
    refute Map.has_key?(away.expedition, "due")
    assert Beam.observe(away, t, :host, 21) == away
    assert Beam.observe(away, nil, nil, 999_999) == away
    next = Beam.observe(away, {:gate, "D07-0002", 1420}, nil, 22)
    assert next.argosy.raw_ice == w.argosy.raw_ice
    assert next.expedition["last"] == away.expedition["last"]
    assert next.argosy.stern["visit"] == "D07-0002"
    row = Return.admission(next.argosy.stern["visit"], next.argosy.stern["entry_bp"], 22_000)
    assert row["entity_id"] != "dredger-07"
    assert row["group"] == row["entity_id"]
    t2 = Return.survey(%{entities: %{row["entity_id"] => row}, owners: %{}})
    assert render_panel(t2, next.expedition) =~ ~s(data-stage="inbound")

    assert render_panel(
             %{t2 | released: true, accepted: true, fragment_y: 204.0},
             next.expedition
           ) =~ ~s(data-stage="clear")

    assert render_panel(
             %{t2 | released: true, accepted: true, fragment_y: 204.0, service: "fueling"},
             next.expedition
           ) =~
             ~s(data-stage="pump")

    assert render_panel(nil, away.expedition) =~ "Off watch"
    assert render_panel(nil, away.expedition) =~ "ICE-0001"
    assert t2.visit == next.argosy.stern["visit"]
    assert t2.ice.id == "ICE-0002"
    assert row["fields"]["dispatch"] =~ "ICE-0002"
    assert next.argosy.stern["entry_bp"] in 1000..2000
  end

  defp render_panel(tug, e) do
    LoomWeb.Instruments.returns(%{tug: tug, expedition: e, __changed__: nil})
    |> Phoenix.HTML.Safe.to_iodata()
    |> IO.iodata_to_binary()
  end
end
