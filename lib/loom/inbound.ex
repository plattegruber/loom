defmodule Loom.Inbound do
  @moduledoc """
  Dynamic holding positions feed one reserved stern. Each inbound
  is a normal ActorSync Dredger. Its checkpoint is also its place in line.
  """
  alias Loom.Return
  @interval 30_000
  @rate 1 - :math.exp(-30 * 20_000 / (5 * 365.25 * 86_400))
  @jupiter [-0.78, 0.57, -0.275]
  # Successive rows straddle the clear corridor to the stern. Keep the
  # original four coordinates so every pre-existing approach resumes in place.
  @offsets {{620, 0}, {-620, 0}, {0, 620}, {0, -620}}
  @clearance 280.0
  # Unreal starts opening foil beyond this distance from the assigned gate.
  @foil_start 55_600.0
  @half_span 2500.0
  @entry_range 61_000.0
  def gate(slot) when is_integer(slot) and slot >= 0 do
    {dx, dz} = elem(@offsets, rem(slot, 4))
    [-91 + dx, 6600 + 1240 * div(slot, 4), 55 + dz]
  end

  def interval, do: @interval
  def arrives?(draw), do: draw < @rate

  def outer?(%{"type" => "dredger", "fields" => %{"dispatch" => order}}),
    do: String.contains?(order, "/outer/")

  def outer?(_), do: false

  defp dot(x, y), do: Enum.zip_with(x, y, &Kernel.*/2) |> Enum.sum()
  defp norm(v), do: :math.sqrt(dot(v, v))
  defp diff(a, b), do: Enum.zip_with(a, b, &Kernel.-/2)
  defp unit(v), do: Enum.map(v, &(&1 / norm(v)))

  def list(%{entities: entities, owners: owners}) do
    for {id, row} <- entities, outer?(row) do
      [visit, variant, ice, fuel, _, _, _, index, route] =
        String.split(row["fields"]["dispatch"], "/")

      slot = String.to_integer(index)
      m = row["motion"]
      # The original route remains authoritative after restarts and when holes open.
      gate = route |> String.split(",") |> Enum.take(3) |> Enum.map(&String.to_integer/1)
      gap = norm(diff(m["p"], gate))

      %{
        id: id,
        visit: visit,
        slot: slot,
        gate: gate,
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

  defp along(p, d, r), do: Enum.zip_with(p, d, &(&1 + r * &2))

  defp projection(p, a, v) do
    case dot(v, v) do
      n when n < 1.0e-12 -> a
      n -> along(a, v, min(1.0, max(0.0, dot(diff(p, a), v) / n)))
    end
  end

  # Closest points on two finite segments, including parallel tracks and
  # ships already parked at a gate. Do not reserve an entire angular sector.
  def separated?(a, b, c, d), do: separated?(a, b, c, d, @clearance)

  defp separated?(a, b, c, d, clearance) do
    u = diff(b, a)
    v = diff(d, c)
    w = diff(a, c)
    uu = dot(u, u)
    uv = dot(u, v)
    vv = dot(v, v)
    det = uu * vv - uv * uv

    interior =
      if det > 1.0e-12 * uu * vv do
        s = (uv * dot(v, w) - vv * dot(u, w)) / det
        t = (uu * dot(v, w) - uv * dot(u, w)) / det

        s >= 0 and s <= 1 and t >= 0 and t <= 1 and
          norm(diff(along(a, u, s), along(c, v, t))) < clearance
      else
        false
      end

    not interior and
      Enum.all?([{a, c, v}, {b, c, v}, {c, a, u}, {d, a, u}], fn {p, start, axis} ->
        norm(diff(p, projection(p, start, axis))) >= clearance
      end)
  end

  # Reserve the wide envelope only where the foil can actually be deployed.
  # An older ship may already have furled its sail and crossed that boundary.
  def routes_clear?(g, p, h, q) do
    separated?(g, p, h, q) and foil_clear?(g, p, h, q) and foil_clear?(h, q, g, p)
  end

  defp foil_clear?(g, p, h, q) do
    if norm(diff(p, g)) > @foil_start do
      start = along(g, unit(diff(p, g)), @foil_start)

      separated?(start, p, h, q, @clearance + @half_span) and
        (norm(diff(q, h)) <= @foil_start or
           separated?(
             start,
             p,
             along(h, unit(diff(q, h)), @foil_start),
             q,
             @clearance + 2 * @half_span
           ))
    else
      true
    end
  end

  defp axis([_, y, _]), do: [-91, y, 55]

  defp clear?([x, y, z], g, p, ships) do
    # Keep the outbound sail lane and Ashgrove clear. A ship must also be
    # able to turn in from its hold without crossing another inbound track.
    (y >= 0 or x * x + z * z > 0.48) and
      (y >= -0.48 or z > 0.12 or abs(x) > abs(y) + 0.04) and
      routes_clear?(g, p, [-91, 1050, 55], [-91, Enum.at(g, 1) + @entry_range, 55]) and
      Enum.all?(ships, fn other ->
        routes_clear?(g, p, other.gate, other.position) and
          routes_clear?(g, p, other.gate, axis(other.gate)) and
          routes_clear?(g, axis(g), other.gate, other.position)
      end)
  end

  defp route(entities, waiting) do
    occupied = MapSet.new(waiting, & &1.slot)
    # Promotion changes the directive before the hull has moved. Keep its
    # radial corridor reserved until it has joined the centreline.
    primary = entities[Return.key(entities)]

    blocks =
      case primary do
        %{"motion" => %{"p" => [x, y, z] = p}}
        when y > 6100 and (abs(x + 91) > 1 or abs(z - 55) > 1) ->
          [%{gate: p, position: axis(p)}]

        _ ->
          []
      end

    ships = blocks ++ waiting
    last = Enum.max(occupied, fn -> -1 end)

    0..(last + 8)
    |> Stream.reject(&MapSet.member?(occupied, &1))
    |> Enum.find_value(fn slot ->
      g = gate(slot)

      if Enum.all?(ships, fn other -> routes_clear?(g, axis(g), other.gate, other.position) end) do
        Enum.find_value(1..64, fn _ ->
          d = direction()
          p = along(g, d, @entry_range)
          if clear?(d, g, p, ships), do: {slot, g, d, p}
        end)
      end
    end)
  end

  def plan(%{entities: entities} = state, closed, now) do
    with {slot, gate, d, p} <- route(entities, list(state)) do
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

      motion =
        Map.merge(row["motion"], %{
          "p" => p,
          "v" => Enum.map(d, &(-55 * &1)),
          "q" => orientation(d)
        })

      {:ok, visit, Map.put(row, "motion", motion)}
    else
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
