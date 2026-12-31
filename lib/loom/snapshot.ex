defmodule Loom.Snapshot do
  @moduledoc "Single-writer local storage. A complete shift replaces the previous one after sync."
  alias Loom.{Argosy, Skiff, Tank}

  @doc "Load a versioned shift. Only an absent file starts a new universe."
  @spec load!(Path.t(), integer()) :: Argosy.t()
  def load!(path, now) do
    case File.read(path) do
      {:ok, bytes} -> decode!(Jason.decode!(bytes))
      {:error, :enoent} -> Argosy.new(now)
      {:error, reason} -> raise File.Error, reason: reason, action: "read", path: path
    end
  end

  @doc "Write beside the destination so a crash before rename leaves the last snapshot intact."
  @spec save!(Path.t(), Argosy.t()) :: :ok
  def save!(path, world) do
    File.mkdir_p!(Path.dirname(path))
    temporary = path <> ".tmp"
    File.write!(temporary, Jason.encode_to_iodata!(%{version: 1, world: world}), [:sync])
    File.rename!(temporary, path)
  end

  defp decode!(%{"version" => 1, "world" => data}) do
    world =
      restore!(
        Argosy,
        Map.merge(
          %{
            "post_a" => %{},
            "post_b" => %{},
            "stern" => nil,
            "raw_ice" => %{},
            "maintenance" => %{},
            "expedition" => %{}
          },
          data
        )
      )

    skiffs =
      Enum.map(world.skiffs, fn item ->
        skiff =
          restore!(
            Skiff,
            Map.merge(
              %{
                "last_bay" => nil,
                "burned_g" => 0,
                "loaded_g" => 0,
                "pump_at" => nil,
                "dry_mass_kg" => 10_800,
                "directive" => nil,
                "payload" => nil,
                "deliveries" => 0,
                "picked_at" => nil,
                "delivered_at" => nil
              },
              item
            )
          )

        %{
          skiff
          | phase: phase!(skiff.phase),
            directive: skiff.directive && restore!(Loom.Directive, skiff.directive),
            payload: skiff.payload && restore!(Loom.Payload, skiff.payload)
        }
      end)

    radio = Enum.map(world.radio, &fields!(&1, [:at, :from, :skiff_id, :text]))

    %{
      world
      | skiffs: skiffs,
        tank: restore!(Tank, world.tank),
        gauge: fields!(world.gauge, [:at, :fuel_kg]),
        radio: radio,
        post_a: trays(world.post_a),
        post_b: trays(world.post_b)
    }
    |> Loom.Post.dispatch()
  end

  defp decode!(_), do: raise(ArgumentError, "unsupported Loom snapshot format")

  defp trays(data), do: Map.new(data, fn {key, p} -> {key, restore!(Loom.Payload, p)} end)

  defp phase!("on_route"), do: :on_route
  defp phase!("waiting"), do: :waiting
  defp phase!("approaching"), do: :approaching
  defp phase!("fueling"), do: :fueling
  defp phase!("departing"), do: :departing

  defp restore!(module, data) do
    keys = module |> struct() |> Map.from_struct() |> Map.keys()
    struct!(module, fields!(data, keys))
  end

  defp fields!(data, keys) do
    Map.new(keys, fn key -> {key, Map.fetch!(data, Atom.to_string(key))} end)
  end
end
