defmodule Loom.Expeditions do
  @moduledoc """
  One statistical expedition pool. The first observation is conditioned on 07
  crossing the approach boundary. Later arrivals wait until the current tug
  clears the outer boundary. No distant vessel has a process or a physics lease.
  """
  @total 20_000

  def count(entities) do
    local = Enum.count(entities, fn {_, row} -> row["type"] == "dredger" end)
    %{total: @total, away: @total - local, local: local}
  end
end

defmodule Loom.Return do
  @moduledoc """
  Resident pilot directive for the return holding the stern reservation. ActorSync's
  durable row is the checkpoint, including the reservation, the separately
  identified catch, cumulative engine meter and last granted pose. A view
  may read that row but cannot create a visit or advance it.
  """
  use GenServer
  @key "dredger-07"
  @visit "D07-0001"
  @hold [-91.0, 1050.0, 55.0]
  # Revision E values come from the closed meshes. Fractions are tuning inputs.
  @catalog %{
    "SplitKeel" => {"Split Keel", 146_631.491, 0.60},
    "OldCrust" => {"Old Crust", 115_288.741, 0.43},
    "BlueShelf" => {"Blue Shelf", 87_579.481, 0.73}
  }
  @stages ~w(approach holding inbound cleared drifting accepted clear)
  @capacity 50_000
  @dry 50_000
  @lip 266.67

  def start_link(opts), do: GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  @impl true
  def init(_) do
    :ok = admit(Loom.Sync)
    {:ok, @visit}
  end

  # ActorSync tombstones a retired entity permanently. Keep the original
  # live identity intact and give each subsequent visit its own flight group.
  def key(entities),
    do:
      Enum.find_value(entities, fn {k, row} ->
        if row["type"] == "dredger" and not Loom.Inbound.outer?(row), do: k
      end)

  defp identity(@visit), do: @key
  defp identity("D07-" <> seq), do: @key <> "-" <> seq

  # Sole writer at admission. Recover the whole existing entity on restart.
  def admit(sync) do
    entities = ActorSync.status(sync).entities
    row = entities[key(entities)]
    w = Loom.Watch.read()

    cond do
      w.expedition["step"] == "away" ->
        :ok

      row ->
        {visit, fuel, _} = decode(row["fields"]["dispatch"])
        {:ok, reserved} = GenServer.call(Loom.Watch, {:reserve_stern, visit, div(fuel, 5)})
        true = reserved * 5 == fuel
        :ok

      true ->
        visit = (w.argosy.stern && w.argosy.stern["visit"]) || @visit
        {:ok, bp} = GenServer.call(Loom.Watch, {:reserve_stern, visit, :rand.uniform(1001) + 999})
        id = identity(visit)

        if existing = entities[id] do
          true = Loom.Inbound.outer?(existing)

          order =
            existing["fields"]["dispatch"] |> String.split("/") |> Enum.take(6) |> Enum.join("/")

          ActorSync.put_fields(sync, id, %{"dispatch" => order <> "/approach"})
        else
          ActorSync.put(sync, admission(visit, bp, System.system_time(:millisecond)))
        end
    end
  end

  def admission(visit, bp, at) do
    key = Enum.at(~w(SplitKeel OldCrust BlueShelf), :erlang.phash2({visit, bp}, 3))

    initial(at, bp, key)
    |> Map.merge(%{"entity_id" => identity(visit), "group" => identity(visit)})
    |> put_in(["fields", "dispatch"], dispatch(bp * 5, "approach", key, nil, visit))
  end

  def initial(at, bp),
    do:
      initial(
        at,
        bp,
        Enum.at(~w(SplitKeel OldCrust BlueShelf), :erlang.phash2({@visit, at, bp}, 3))
      )

  def initial(at, bp, key) when bp in 1000..2000 do
    fuel = div(bp * @capacity, 10_000)

    %{
      "entity_id" => @key,
      "type" => "dredger",
      "group" => @key,
      "fields" => %{
        "dispatch" => dispatch(fuel, "approach", key),
        "meter" => 0.0,
        "fragment" => "gripped",
        "sail" => "0,0,0,0,0,0"
      },
      "motion" => %{
        "at" => at,
        "frame" => "world",
        "origin" => 0,
        "p" => [-91.0, 61466.67, 55.0],
        "v" => [0.0, -60.0, 0.0],
        "q" => [0.0, 0.0, 1.0, 0.0],
        "w" => [0.0, 0.0, 0.0],
        "sleeping" => false
      }
    }
  end

  defp dispatch(fuel, phase, key, accepted \\ nil, visit \\ @visit) do
    true = Map.has_key?(@catalog, key)

    Enum.join(
      [visit, key, "ICE-" <> String.replace_prefix(visit, "D07-", ""), fuel, "Stern", 1050, phase] ++
        if(accepted, do: [accepted], else: []),
      "/"
    )
  end

  defp decode(order) do
    ["D07-" <> seq = visit, key, "ICE-" <> seq, fuel, "Stern", "1050", phase | _] =
      String.split(order, "/")

    true = Map.has_key?(@catalog, key) and phase in @stages
    {visit, String.to_integer(fuel), phase}
  end

  defp ice(order) do
    [_, key, id, _, _, _, _ | tail] = String.split(order, "/")
    {name, kg, fraction} = Map.fetch!(@catalog, key)

    %{
      id: id,
      variant: key,
      mass_kg: kg,
      name: name,
      recoverable: fraction,
      accepted_at: if(tail != [], do: String.to_integer(hd(tail)))
    }
  end

  defp fragment("gripped"), do: nil

  defp fragment(raw) when is_binary(raw) do
    case Enum.map(String.split(raw, ","), fn part ->
           case Float.parse(part) do
             {value, ""} when abs(value) < 1.0e6 -> value
             _ -> :bad
           end
         end) do
      [x, y, z, u, v, w, a, b, c, d, i, j, k]
      when :bad not in [x, y, z, u, v, w, a, b, c, d, i, j, k] ->
        %{
          x: x,
          y: y,
          z: z,
          v: v,
          side2: u * u + w * w,
          spin2: i * i + j * j + k * k,
          q2: a * a + b * b + c * c + d * d
        }

      _ ->
        :invalid
    end
  end

  defp fragment(_), do: :invalid

  defp norm2(v), do: Enum.sum(Enum.map(v, &(&1 * &1)))

  defp settled?(m) do
    delta = Enum.zip_with(m["p"], @hold, &Kernel.-/2)

    norm2(delta) < 0.25 * 0.25 and norm2(m["v"]) < 0.04 * 0.04 and
      norm2(m["w"]) < 0.007 * 0.007 and abs(Enum.at(m["q"], 2)) > 0.99995
  end

  # A current, witnessed checkpoint is required at every irreversible edge.
  def report(d, %{"name" => _, "at" => _, "args" => %{"visit" => _}} = msg, :live) do
    id = key(d.entities)
    if id && Map.get(msg, "entity_id", id) == id, do: receipt(d, id, msg), else: {d, "hold"}
  end

  def report(d, _, _), do: {d, "hold"}

  defp receipt(d, key, %{"name" => name, "at" => at, "args" => %{"visit" => tag}}) do
    row = d.entities[key]
    fields = row["fields"]
    order = fields["dispatch"]
    {visit, fuel, phase} = decode(order)
    load = ice(order)
    m = row["motion"]
    [x, y, z] = m["p"]
    [u, v, w] = m["v"]
    body = fragment(fields["fragment"])
    steady = abs(Enum.at(m["q"], 2)) > 0.999999 and norm2(m["w"]) < 1.0e-8
    axis = abs(x + 91) < 0.12 and abs(z - 55) < 0.12 and u * u + w * w < 0.000025

    coast =
      is_map(body) and abs(body.x + 91) < 0.55 and abs(body.z - 55) < 0.55 and
        abs(body.v + 1.65) < 0.05 and body.side2 < 0.0001 and body.spin2 < 1.0e-7 and
        abs(body.q2 - 1) < 0.00001

    grant = match?(%{seq: seq} when seq > 0, d.grants[key]) and abs(at - m["at"]) <= 700

    next =
      case {phase, name} do
        {"approach", "on_station"} ->
          if is_nil(body) and settled?(m), do: "holding"

        {"holding", "lane_open"} ->
          if is_nil(body) and settled?(m) and steady, do: "inbound"

        {"inbound", "aligned"} ->
          if is_nil(body) and axis and steady and y > 390 and y < 475 and abs(v + 1.65) < 0.04,
            do: "cleared"

        {"cleared", "released"} ->
          if coast and axis and steady and body.y > 290 and body.y < 330 and y > body.y + 12 and
               y < 355,
             do: "drifting"

        {"drifting", "through"} ->
          if coast and body.y < @lip - 59 and y > 300 and y < 355 and axis and steady and
               abs(v) < 0.05,
             do: "accepted"

        {"accepted", "clear"} ->
          if not is_nil(load.accepted_at) and coast and body.y < @lip - 59 and steady and
               norm2(m["v"]) < 0.04 * 0.04 and norm2([x + 1, y - 340, z - 55]) < 0.25 * 0.25,
             do: "clear"

        _ ->
          nil
      end

    if grant and visit == tag and next do
      time = if next == "accepted", do: m["at"], else: load.accepted_at
      {:patch, %{"dispatch" => dispatch(fuel, next, load.variant, time, visit)}, "confirmed"}
    else
      {d, "hold"}
    end
  end

  def survey(%{entities: all, owners: owners}) do
    if id = key(all), do: survey_row(id, all[id], all, owners)
  end

  def survey(_), do: nil

  defp survey_row(key, row, all, owners) do
    {id, fuel, phase} = decode(row["fields"]["dispatch"])
    item = ice(row["fields"]["dispatch"])
    body = fragment(row["fields"]["fragment"])
    released = is_map(body)
    m = row["motion"]
    [_, y, _] = m["p"]
    speed = :math.sqrt(norm2(m["v"]))
    burned = row["fields"]["meter"]
    parts = String.split(row["fields"]["dispatch"], "/")
    service = Enum.at(parts, 8)
    received = String.to_integer(Enum.at(parts, 9, "0")) / 1000
    beam = Loom.Beam.telemetry(parts, row["fields"]["sail"])
    # ActorSync owns the Dredger checkpoint. Reconstruct its vehicle from
    # the original load, transferred fuel and cumulative engine meter.
    initial = Loom.FuelTank.new(Loom.Mass.kg(@capacity), Loom.Mass.kg(fuel + received))

    vehicle =
      Loom.Vehicle.new(Loom.Mass.kg(@dry), initial) |> Loom.Vehicle.meter(Loom.Mass.kg(burned))

    left = Loom.Mass.to_kg(Loom.Vehicle.fuel(vehicle))
    distance = y - @lip

    status =
      cond do
        owners[key] != :physics ->
          "Flight held"

        beam ->
          beam.label

        service ->
          Map.fetch!(
            %{
              "waiting" => "Queued for H03",
              "outside" => "Turning for H03",
              "gallery" => "Alongside Argosy",
              "descend" => "Aligning with H03",
              "approach" => "Docking at H03",
              "fueling" => "Refueling at H03",
              "disconnect" => "Disconnecting H03",
              "withdraw" => "Backing out of H03",
              "rise" => "Climbing clear of H03",
              "outbound" => "To sail corridor",
              "ready" => "Awaiting beam clearance"
            },
            service
          )

        phase == "clear" ->
          "Clear of the stern"

        phase == "accepted" ->
          "Raw ice received · clearing lane"

        released and speed < 0.05 ->
          "Tug stopped · ice in transit"

        released ->
          "Ice coasting · tug braking"

        phase == "cleared" ->
          "Cleared for release"

        phase == "inbound" ->
          "Final approach"

        phase == "holding" ->
          "Holding at the stern"

        y > 60400 ->
          "Under sail"

        y > 56000 ->
          "Reeling in the sail"

        speed < 0.05 ->
          "Confirming stop"

        speed < 59.99 ->
          "Braking"

        true ->
          "Coasting"
      end

    %{
      visit: id,
      ice: item,
      released: released,
      fragment_y: if(released, do: body.y),
      accepted: phase in ["accepted", "clear"],
      fuel: left * 1.0,
      capacity: @capacity,
      initial: fuel,
      used: burned,
      mass:
        1.0 *
          Loom.Mass.to_kg(
            Loom.Vehicle.mass(vehicle, Loom.Mass.kg(if(released, do: 0, else: item.mass_kg)))
          ),
      phase: phase,
      status: status,
      service: service,
      beam: beam,
      received: received,
      distance:
        cond do
          beam ->
            max(0.0, 64000.0 + y)

          service ->
            :math.sqrt(
              norm2(Enum.zip_with(m["p"], Loom.Service.destination(service), &Kernel.-/2))
            )

          true ->
            distance
        end,
      remaining: max(0.0, y - 1050),
      speed: speed,
      fleet: Loom.Expeditions.count(all),
      physics: owners[key] == :physics,
      q: m["q"],
      position: m["p"],
      velocity: m["v"],
      at: m["at"]
    }
  end
end
