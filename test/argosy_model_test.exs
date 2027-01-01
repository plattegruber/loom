defmodule LoomWeb.ArgosyModelTest do
  use ExUnit.Case, async: true
  alias Loom.BerthRegister.Entry
  alias Loom.{Mass, Refueling, Universe}
  alias LoomWeb.ArgosyModel

  defp entry(kind, id, grams),
    do: %Entry{kind: kind, id: id, phase: :fueling, lanes: [2], amount: Mass.grams(grams)}

  test "an occupied hangar has a level only while a metered transfer runs" do
    w = Universe.new(0)
    [first | rest] = w.skiffs
    visit = %Refueling.Transfer{loaded: Mass.grams(60_400), pump_at: 0}
    first = %{first | activity: %{first.activity | phase: :fueling, transfer: visit}}
    w = %{w | skiffs: [first | rest]}
    entry = entry(:courier, first.id, 140_000)

    assert ArgosyModel.transfer(w, %{entry | phase: :fueling}) == %{
             received_kg: 60,
             order_kg: 200
           }

    for phase <- [:waiting, :reserved, :approaching, :departing, :on_route] do
      assert ArgosyModel.transfer(w, %{entry | phase: phase}) == nil
    end
  end

  test "a transfer with nothing metered yet has no level, rather than zero" do
    w = Universe.new(0)
    [first | rest] = w.skiffs
    visit = %Refueling.Transfer{loaded: Mass.grams(0), pump_at: nil}
    first = %{first | activity: %{first.activity | phase: :fueling, transfer: visit}}

    assert ArgosyModel.transfer(%{w | skiffs: [first | rest]}, entry(:courier, first.id, 80_000)) ==
             nil

    assert ArgosyModel.transfer(w, entry(:dredger, :dredger, 12_000_000)) == nil
  end

  test "Dredger 07 counts up from its service order" do
    entry = entry(:dredger, :dredger, 7_800_000)

    assert ArgosyModel.transfer(Universe.new(0), entry) ==
             %{received_kg: 4_200, order_kg: 12_000}
  end

  test "craft without a metered visit never invent one" do
    entry = entry(:maintenance, "dt-01", 40_000)

    for kind <- [:maintenance, :rim_drone] do
      assert ArgosyModel.transfer(Universe.new(0), %{entry | kind: kind}) == nil
    end
  end

  test "all connected spheres carry the one shared gauge" do
    w = Universe.new(0)
    assert ArgosyModel.spheres(w.argosy.tank) == "P01"
    joined = Loom.Tank.commission(w)

    assert ArgosyModel.spheres(joined.argosy.tank) |> String.split(", ") |> length() ==
             div(Loom.Tank.capacity_kg(joined.argosy.tank), 60_000)
  end

  test "the intake follows the stern reservation to the end of the visit" do
    a = Universe.new(0).argosy
    assert ArgosyModel.intake(a) == "Clear"
    slot = %{"visit" => "D07-0001"}
    assert ArgosyModel.intake(%{a | stern: slot}) == "D07-0001 reserved"

    assert ArgosyModel.intake(%{a | stern: Map.put(slot, "phase", "drifting")}) ==
             "D07-0001 ice in transit"

    assert ArgosyModel.intake(%{a | stern: Map.put(slot, "phase", "clear")}) == "Clear"
  end

  test "the array is lit only by power Unreal reports" do
    lit = %{physics: true, beam: %{power: 2999.6, limit: 3000}}
    assert ArgosyModel.array(lit, %{}) == {:lit, 2999, 3000}

    # A held flight keeps its last reading. That is not light.
    assert ArgosyModel.array(%{lit | physics: false}, %{"step" => "light"}) == {:idle, "Booked"}
    assert ArgosyModel.array(nil, %{"step" => "coast"}) == {:idle, "Window closed"}
    assert ArgosyModel.array(nil, %{}) == {:idle, "No beam booked"}
  end
end
