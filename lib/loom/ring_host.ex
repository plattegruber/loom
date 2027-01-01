defmodule Loom.RingHost do
  @moduledoc """
  Ring Eight commissioning world. One rigid compound owns the eight
  attached engines. Its in-flight checkpoint and signed installation are
  stored by ActorSync. The foreman journal stores decisions and fuel ledgers.
  """
  @behaviour ActorSync.Host
  alias Loom.{Ring, Mass}
  @id "r8-b1-0002"
  @seated [63.37634664, 0.0, -0.066367575]
  @q [0.0, 0.00104725336, 0.0, 0.99999945163]

  def id, do: @id
  def seat, do: @seated
  def rotation, do: @q

  def options(path, key) do
    [
      name: Loom.RingSync,
      world: "ring-eight",
      port: 14474,
      key: key,
      host: __MODULE__,
      store: path,
      transport: :local_dev,
      types: %{
        "chord" => %{
          version: 1,
          binding: :spawn_if_missing,
          fields: [{"order", :string, :elixir}, {"progress", :string, :unreal_while_granted}],
          events: %{"latched" => %{"visit" => :string}, "secured" => %{"visit" => :string}}
        }
      }
    ]
  end

  def initial(at) do
    %{
      "entity_id" => @id,
      "type" => "chord",
      "schema" => 1,
      "group" => @id,
      "rev" => 0,
      "binding" => "spawn_if_missing",
      "fields" => %{"order" => "waiting", "progress" => "0/0/0/0/0/0/0/0/0"},
      "motion" => %{
        "at" => at,
        "frame" => "world",
        "origin" => 0,
        "p" => [66, -84, 8],
        "v" => [0, 0, 0],
        "w" => [0, 0, 0],
        "q" => [0, 0, 0, 1],
        "sleeping" => false
      }
    }
  end

  @impl true
  def load(path) when is_binary(path), do: load({path, System.get_env("RING_PICKUP") == "1"})

  def load({path, :workfront}) do
    data = load({path, true})

    data =
      update_in(
        data.entities,
        &Map.put_new_lazy(&1, Loom.RingLine.id(), fn ->
          e = initial(System.system_time(:millisecond))

          %{
            e
            | "entity_id" => Loom.RingLine.id(),
              "group" => Loom.RingLine.id(),
              "type" => "workfront",
              "fields" => Loom.RingLine.initial_fields(),
              "motion" => %{e["motion"] | "p" => [0, 0, 0]}
          }
        end)
      )

    update_in(
      data.entities,
      &Map.put_new_lazy(&1, Loom.OldTown.id(), fn ->
        e = initial(System.system_time(:millisecond))

        %{
          e
          | "entity_id" => Loom.OldTown.id(),
            "group" => Loom.OldTown.id(),
            "type" => "dipole",
            "fields" => %{"order" => "waiting", "progress" => "ready"},
            "motion" => %{
              e["motion"]
              | "p" => Loom.OldTown.dock(),
                "q" => Loom.OldTown.rotation()
            }
        }
      end)
    )
  end

  def load({path, pickup}) do
    if Loom.Checkpoint.present?(path) do
      Loom.Flight.load(path)
    else
      e = initial(System.system_time(:millisecond))

      e =
        if pickup,
          do: put_in(e, ["fields", "progress"], "8/0/0/0/0/0/0/0/0"),
          else: e

      %{entities: %{@id => e}}
    end
  end

  @impl true
  def save({path, _}, data), do: Loom.Flight.save(path, data)
  def save(path, data), do: Loom.Flight.save(path, data)

  @impl true
  def advance(e, t, _), do: update_in(e, ["motion", "at"], &max(t, &1))

  def meters(s) when is_binary(s) do
    case String.split(s, "/") do
      [step | values]
      when (length(values) == 8 and step in ~w(0 1 2 3 4 5 6 8)) or
             (length(values) == 80 and step in ~w(8 9)) or
             (length(values) == 24 and step in ~w(6 7)) ->
        g = Enum.map(Enum.take(values, 8), &Integer.parse/1)

        if Enum.all?(g, &match?({n, ""} when n >= 0 and n <= 110_000, &1)) do
          {step, Enum.map(g, fn {v, _} -> Mass.grams(v) end)}
        else
          :invalid
        end

      _ ->
        :invalid
    end
  end

  def meters(_), do: :invalid

  def withdrawal("7/" <> fields = progress) do
    with {"7", burns} <- meters(progress),
         true <- Enum.all?(burns, &(Mass.to_grams(&1) > 0)),
         values when length(values) == 24 <- String.split(fields, "/"),
         pairs <- Enum.drop(values, 8) |> Enum.chunk_every(2),
         true <-
           Enum.all?(pairs, fn [x, v] ->
             match?({d, ""} when d in 11_965_000..12_035_000, Integer.parse(x)) and
               match?({speed, ""} when abs(speed) <= 1_000, Integer.parse(v))
           end) do
      Enum.map(pairs, fn [x, _] -> String.to_integer(x) / 1_000_000 end)
    else
      _ -> nil
    end
  end

  def withdrawal(_), do: nil

  # Each entry contains the assigned pad, phase, ms of contact, offset in
  # micrometres and closing velocity in micrometres per second.
  def pads(progress) do
    case String.split(progress, "/") do
      [stage | xs] when stage in ["8", "9"] and length(xs) == 80 ->
        xs
        |> Enum.drop(8)
        |> Enum.chunk_every(9)
        |> Enum.map(fn fields ->
          Enum.map(fields, fn v ->
            case Integer.parse(v) do
              {n, ""} -> n
              _ -> nil
            end
          end)
        end)

      _ ->
        []
    end
  end

  defp locked?(samples) do
    length(samples) == 8 and
      Enum.all?(Enum.with_index(samples), fn
        {[i, 3, 3500, x, y, z, 0, 0, 0], i}
        when is_integer(x) and is_integer(y) and is_integer(z) ->
          x * x + y * y + z * z <= 1502 * 1502

        _ ->
          false
      end)
  end

  @impl true
  def report(
        d,
        %{"name" => "secured", "entity_id" => @id, "at" => at, "args" => %{"visit" => tag}},
        :live
      ) do
    e = d.entities[@id]
    m = e["motion"]
    p = e["fields"]["progress"]

    with true <- tag == Ring.pickup(1) and e["fields"]["order"] == tag,
         %{seq: n} when n > 0 <- d.grants[@id],
         true <- abs(at - m["at"]) <= 700,
         {"9", burns} <- meters(p),
         true <- Enum.all?(burns, &(Mass.to_grams(&1) in 1..69_999)),
         true <- locked?(pads(p)),
         true <- aligned?(m, [66, -84, 8], [0, 0, 0, 1]) do
      {:patch, %{"order" => "secured/" <> Ring.grant(1)}, "secured"}
    else
      _ -> {d, "hold"}
    end
  end

  def report(
        d,
        %{"name" => "latched", "entity_id" => @id, "at" => at, "args" => %{"visit" => tag}},
        :live
      ) do
    e = d.entities[@id]
    m = e["motion"]

    with true <- tag == Ring.grant(1) and e["fields"]["order"] == tag,
         %{seq: n} when n > 0 <- d.grants[@id],
         true <- abs(at - m["at"]) <= 700,
         {"5", burns} <- meters(e["fields"]["progress"]),
         true <- Enum.all?(burns, &(Mass.to_grams(&1) > 0)),
         true <- aligned?(m, @seated, @q) do
      {:patch, %{"order" => "installed/" <> tag}, "installed"}
    else
      _ -> {d, "hold"}
    end
  end

  def report(d, _, _), do: {d, "hold"}

  defp aligned?(m, position, orientation) do
    # 4 mm of translation and 0.0001 radians at a 33 m arm fit the
    # measured 9.78 mm bore allowance. A sign-flipped quaternion is equivalent.
    diff = fn a, b -> Enum.zip_with(a, b, &(&1 - &2)) end
    sq = fn xs -> Enum.sum(Enum.map(xs, &(&1 * &1))) end
    q = m["q"]

    sq.(diff.(m["p"], position)) <= 0.004 * 0.004 and sq.(m["v"]) < 0.003 * 0.003 and
      sq.(m["w"]) < 1.0e-8 and
      min(sq.(diff.(q, orientation)), sq.(diff.(q, Enum.map(orientation, &(-&1))))) < 2.5e-9
  end
end
