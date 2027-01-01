defmodule Loom.Inbound do
  @moduledoc """
  Four approach lanes, independent of the single reserved stern. Each inbound
  is a normal ActorSync Dredger. Its checkpoint is also its place in line.
  """
  alias Loom.Return
  @interval 30_000
  @rate 1 - :math.exp(-30 * 20_000 / (5 * 365.25 * 86_400))
  @jupiter [-0.78, 0.57, -0.275]
  @gates [[529, 6600, 55], [-711, 6600, 55], [-91, 6600, 675], [-91, 6600, -565]]

  def interval, do: @interval
  def arrives?(draw), do: draw < @rate
  def capacity, do: length(@gates)

  def outer?(%{"type" => "dredger", "fields" => %{"dispatch" => order}}),
    do: String.contains?(order, "/outer/")

  def outer?(_), do: false

  defp dot(x, y), do: Enum.zip_with(x, y, &Kernel.*/2) |> Enum.sum()
  defp norm(v), do: :math.sqrt(dot(v, v))
  defp diff(a, b), do: Enum.zip_with(a, b, &Kernel.-/2)
  defp unit(v), do: Enum.map(v, &(&1 / norm(v)))

  def list(%{entities: entities, owners: owners}) do
    for {id, row} <- entities, outer?(row) do
      [visit, variant, ice, fuel, _, _, _, index, _] =
        String.split(row["fields"]["dispatch"], "/")

      slot = String.to_integer(index)
      m = row["motion"]
      gap = norm(diff(m["p"], Enum.fetch!(@gates, slot)))

      %{
        id: id,
        visit: visit,
        slot: slot,
        variant: variant,
        ice: ice,
        bp: div(String.to_integer(fuel), 5),
        range: gap,
        speed: norm(m["v"]),
        physics: owners[id] == :physics,
        ready: gap < 0.25 and norm(m["v"]) < 0.02 and norm(m["w"]) < 0.001,
        serial: serial(visit),
        position: m["p"]
      }
    end
    |> Enum.sort_by(& &1.serial)
  end

  def list(_), do: []

  defp serial("D07-" <> seq), do: String.to_integer(seq)

  defp direction do
    z = 2 * :rand.uniform() - 1
    r = :math.sqrt(1 - z * z)
    a = 2 * :math.pi() * :rand.uniform()
    d = [r * :math.cos(a), r * :math.sin(a), z]
    if dot(d, @jupiter) > 0, do: Enum.map(d, &(-&1)), else: d
  end

  # The hull's positive Y points towards its gate, including while braking.
  defp orientation([x, y, z]), do: unit([-z, 0.0, x, 1.0 - y])

  defp clear?([x, y, z] = d, gate, ships) do
    # Keep the innermost approach, outbound sail lane and collimator clear.
    clear_axis = y >= 0 or x * x + z * z > 0.48
    clear_horn = y >= -0.48 or z > 0.12 or abs(x) > abs(y) + 0.04

    clear_axis and clear_horn and
      Enum.all?(ships, fn other ->
        v = diff(other.position, gate)
        # Avoid crossing a descending neighbour or overflying a waiting ship.
        ahead = max(0.0, dot(v, d))

        norm(diff(v, Enum.map(d, &(&1 * ahead)))) > 280 and
          (other.range < 10 or
             dot(unit(diff(other.position, Enum.at(@gates, other.slot))), d) < 0.965)
      end)
  end

  def plan(%{entities: entities} = state, closed, now) do
    waiting = list(state)
    slots = Enum.to_list(0..(capacity() - 1)) -- Enum.map(waiting, & &1.slot)

    with [slot | _] <- Enum.shuffle(slots),
         gate = Enum.at(@gates, slot),
         d when is_list(d) <-
           Enum.find_value(1..128, fn _ ->
             ray = direction()
             if clear?(ray, gate, waiting), do: ray
           end) do
      ids =
        for {_, %{"type" => "dredger"} = row} <- entities,
            do: serial(hd(String.split(row["fields"]["dispatch"], "/")))

      visit = "D07-" <> String.pad_leading(to_string(Enum.max([closed | ids]) + 1), 4, "0")
      row = Return.admission(visit, 999 + :rand.uniform(1001), now)

      row =
        update_in(
          row,
          ["fields", "dispatch"],
          &String.replace_suffix(
            &1,
            "/approach",
            "/outer/#{slot}/#{Enum.join(gate ++ orientation(d), ",")}"
          )
        )

      p = Enum.zip_with(gate, d, &(&1 + 61000 * &2))

      motion =
        Map.merge(row["motion"], %{
          "p" => p,
          "v" => Enum.map(d, &(-55 * &1)),
          "q" => orientation(d)
        })

      {:ok, visit, Map.put(row, "motion", motion)}
    else
      [] -> :full
      nil -> :busy
    end
  end

  # Called only from the serial flight publisher, including manual requests.
  def arrive do
    state = ActorSync.status(Loom.Sync)
    world = Loom.Watch.read()

    case plan(state, world.expedition["closed"] || 0, System.system_time(:millisecond)) do
      {:ok, visit, row} ->
        case ActorSync.put(Loom.Sync, row) do
          :ok -> {:ok, visit}
          _ -> :busy
        end

      other ->
        other
    end
  end
end
