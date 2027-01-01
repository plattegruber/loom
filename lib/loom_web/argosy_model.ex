defmodule LoomWeb.ArgosyModel do
  @moduledoc """
  What Mission Control can show on the 3D model of Argosy, read from the watch.

  The model is a private asset. It sits beside the snapshot, outside Git and the
  release. Without it the observation deck shows its stills.
  """
  alias Loom.{Beam, BerthRegister, Mass, Service, Skiff, Tank}

  @file_name "argosy.glb"
  @sphere_kg 60_000

  @typedoc "Propellant received in kg during this visit, and the whole order."
  @type transfer :: %{received_kg: non_neg_integer(), order_kg: pos_integer()}

  @doc "The folder that may hold the model. It follows the snapshot onto the production volume."
  @spec folder() :: String.t()
  def folder do
    Application.fetch_env!(:loom, :snapshot)
    |> Path.expand()
    |> Path.dirname()
    |> Path.join("models")
  end

  @spec available?() :: boolean()
  def available?, do: folder() |> Path.join(@file_name) |> File.regular?()

  @doc "Connected spheres share one gauge, so the model shows them all at the same level."
  @spec spheres(Tank.t()) :: String.t()
  def spheres(tank) do
    connected = tank |> Tank.capacity_kg() |> div(@sphere_kg) |> max(1) |> min(10)
    Enum.map_join(1..connected, ", ", &"P#{String.pad_leading(to_string(&1), 2, "0")}")
  end

  @doc """
  Progress of a transfer the watch has metered. Without Unreal the watch books a
  whole Skiff order as it completes, so there is nothing to show until then.
  Maintenance craft and drones report only what they still need.
  """
  @spec transfer(Loom.Universe.t(), BerthRegister.Entry.t()) :: transfer() | nil
  def transfer(_, %{phase: phase}) when phase != :fueling, do: nil

  def transfer(_, %{kind: :dredger, amount: remaining}),
    do: progress(Service.order_g() - Mass.to_grams(remaining), Service.order_g())

  def transfer(world, %{kind: :courier, id: id, amount: remaining}) do
    %Skiff{activity: %{transfer: %{loaded: loaded}}} = Enum.find(world.skiffs, &(&1.id == id))
    progress(Mass.to_grams(loaded), Mass.to_grams(Mass.add(loaded, remaining)))
  end

  def transfer(_, _), do: nil

  # Whole kilograms, rounded down. A hangar never looks finished early.
  defp progress(received, order) when received >= 1000,
    do: %{received_kg: div(received, 1000), order_kg: div(order, 1000)}

  defp progress(_, _), do: nil

  @doc "What the stern intake is doing, from the reservation the watch holds."
  @spec intake(Loom.Argosy.t()) :: String.t()
  def intake(%{stern: nil}), do: "Clear"
  def intake(%{stern: %{"phase" => "clear"}}), do: "Clear"

  def intake(%{stern: %{"visit" => visit} = slot}) do
    stage =
      case slot["phase"] do
        "holding" -> "holding"
        "inbound" -> "on final approach"
        "cleared" -> "cleared for release"
        "drifting" -> "ice in transit"
        "accepted" -> "ice received"
        _ -> "reserved"
      end

    "#{visit} #{stage}"
  end

  @doc "Beam power in GW while Unreal reports the sail illuminated. Otherwise, the booking in words."
  @spec array(map() | nil, map()) :: {:lit, pos_integer(), pos_integer()} | {:idle, String.t()}
  def array(%{physics: true, beam: %{power: power, limit: limit}}, _) when power >= 1,
    do: {:lit, trunc(power), limit}

  def array(_, %{"step" => step}) when step in ["coast", "handoff"], do: {:idle, "Window closed"}

  def array(_, expedition) do
    if Map.has_key?(Beam.labels(), expedition["step"]),
      do: {:idle, "Booked"},
      else: {:idle, "No beam booked"}
  end
end
