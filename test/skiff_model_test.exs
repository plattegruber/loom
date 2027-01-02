defmodule LoomWeb.SkiffModelTest do
  use ExUnit.Case, async: true
  alias Loom.{CargoHold, Mass, Post, Skiff, Universe}
  alias LoomWeb.SkiffModel

  setup do
    w = Universe.new(0)
    %{world: w, ship: hd(w.skiffs)}
  end

  test "the level never rounds up past what is aboard, and the pilot's reserve sets the warning",
       %{ship: ship} do
    read = fn grams -> ship |> Skiff.with_fuel(Mass.grams(grams)) |> SkiffModel.propellant() end
    assert read.(175_440) == %{kg: 175, max_kg: 200, low: false}
    assert read.(90_001) == %{kg: 90, max_kg: 200, low: false}
    assert read.(90_000) == %{kg: 90, max_kg: 200, low: true}
    assert read.(999) == %{kg: 0, max_kg: 200, low: true}
  end

  test "a parcel is shown aboard only while the hold has custody", %{world: w, ship: ship} do
    parcel = Post.parcel(w, ship)
    kg = Mass.to_kg(parcel.mass)

    assert SkiffModel.parcel(w, ship) ==
             %{label: "Parcel #{parcel.id}", aboard: false, note: "At A · #{kg} kg"}

    loaded = %{ship | cargo: %CargoHold{payload: parcel}}

    assert SkiffModel.parcel(%{w | post_a: %{}}, loaded) ==
             %{label: "Parcel #{parcel.id}", aboard: true, note: "On board · #{kg} kg"}
  end

  test "a Skiff awaiting orders claims no parcel", %{world: w, ship: ship} do
    assert %{aboard: false, note: "No order"} =
             SkiffModel.parcel(w, %{ship | current_delivery: nil})
  end
end
