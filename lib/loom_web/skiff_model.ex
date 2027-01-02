defmodule LoomWeb.SkiffModel do
  @moduledoc """
  What the Fleet page can show on the 3D model of a Skiff, read from the watch.

  One model stands for the fleet, so its web copy carries no hull number. The clips
  have no reading. The watch knows who holds the parcel, not the angle of a clip.
  """
  alias Loom.{Mass, Post, Skiff, Vehicle}

  @spec available?() :: boolean()
  def available?, do: LoomWeb.Models.present?(~w(skiff-fleet.glb dispatch-pod.glb))

  @doc "Whole kilograms aboard, rounded down, and whether the pilot has reached the reserve."
  @spec propellant(Skiff.t()) :: %{kg: non_neg_integer(), max_kg: number(), low: boolean()}
  def propellant(ship) do
    %{
      kg: ship.vehicle |> Vehicle.fuel() |> Mass.to_kg() |> trunc(),
      max_kg: Mass.to_kg(ship.vehicle.tank.capacity),
      low: Skiff.low_fuel?(ship)
    }
  end

  @doc "The parcel on the current order, and where it is."
  @spec parcel(Loom.Universe.t(), Skiff.t()) :: %{
          label: String.t(),
          aboard: boolean(),
          note: String.t()
        }
  def parcel(_, %{current_delivery: nil}),
    do: %{label: "Parcel", aboard: false, note: "No order"}

  def parcel(world, ship) do
    aboard = Post.loaded?(ship)
    place = if aboard, do: "On board", else: "At #{ship.current_delivery.directive.pickup}"
    kg = Mass.to_kg(Post.parcel(world, ship).mass)
    %{label: "Parcel #{Post.label(ship)}", aboard: aboard, note: "#{place} · #{kg} kg"}
  end
end
