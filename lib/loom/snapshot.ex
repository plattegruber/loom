defmodule Loom.Snapshot do
  @moduledoc """
  The v1 file is also a rollback contract. Rebuild components on read and
  flatten only at this boundary. Older readers ignore extra pilot and receipt
  fields. ActorSync continues to own the separate flight checkpoint.
  """
  alias Loom.{
    Argosy,
    CargoHold,
    Delivery,
    Directive,
    FuelTank,
    Maintenance,
    Mass,
    Payload,
    Post,
    Refueling,
    Skiff,
    Tank,
    Universe,
    Vehicle
  }

  @doc "Load the watch. Only an absent file starts a new universe."
  @spec load!(Path.t(), integer()) :: Universe.t()
  def load!(path, now) do
    Loom.Checkpoint.read(path, fn bytes -> decode!(Jason.decode!(bytes)) end, fn ->
      Universe.new(now)
    end)
  end

  @doc "Sync beside the destination before atomically replacing the previous shift."
  @spec save!(Path.t(), Universe.t()) :: :ok
  def save!(path, world) do
    File.mkdir_p!(Path.dirname(path))
    temp = path <> ".tmp"
    File.write!(temp, Jason.encode_to_iodata!(%{version: 1, world: encode(world)}), [:sync])
    File.rename!(temp, path)
  end

  defp encode(w) do
    a = w.argosy

    %{
      at: w.at,
      radio: w.radio,
      flight: encode_flight(w.flight),
      air: w.air,
      expedition: w.expedition,
      skiffs: Enum.map(w.skiffs, &encode_ship/1),
      post_a: trays(w.post_a, &encode_payload/1),
      post_b: trays(w.post_b, &encode_payload/1),
      relief: Loom.RimVisit.encode(w.relief),
      fuel_net: if(w.fuel_net, do: Loom.FuelNet.encode(w.fuel_net)),
      tanker_clearance: Loom.TankerClearance.encode(w.tanker_clearance),
      tankers: Enum.map(Enum.sort(w.tankers), fn {_, s} -> Loom.Tanker.encode(s) end),
      rim_drones: Map.new(w.rim_drones, fn {id, d} -> {id, Loom.RimDrone.encode(d)} end),
      maintenance: trays(w.maintenance, &encode_worker/1),
      stern: a.stern,
      raw_ice: a.raw_ice,
      gauge: a.gauge,
      batch: a.batch,
      departures: a.departures,
      delivered_kg: Mass.to_kg(a.delivered),
      tank: %{
        id: a.tank.id,
        owner: a.tank.owner,
        fuel_kg: Tank.stock_kg(a.tank),
        capacity_kg: Tank.capacity_kg(a.tank)
      }
    }
  end

  defp encode_flight({:held, at}), do: at
  defp encode_flight(:flying), do: "flying"
  defp encode_flight(nil), do: nil

  defp encode_ship(s) do
    transfer = Map.get(s.activity, :transfer)
    receipt = s.last_receipt
    visit_load = if transfer, do: transfer.loaded, else: s.pilot.last_fill

    %{
      id: s.id,
      fuel_kg: Mass.to_kg(Vehicle.fuel(s.vehicle)),
      burned_g: Mass.to_grams(s.vehicle.burned),
      dry_mass_kg: Mass.to_kg(s.vehicle.dry_mass),
      phase: s.activity.phase,
      due_at: s.activity.due_at,
      hangar_id: Skiff.berth(s),
      requested_at: Skiff.requested_at(s),
      loaded_g: if(visit_load, do: Mass.to_grams(visit_load), else: 0),
      pump_at: transfer && transfer.pump_at,
      last_bay: s.pilot.last_berth,
      rack_approach: s.pilot.rack_approach,
      last_fill_g: s.pilot.last_fill && Mass.to_grams(s.pilot.last_fill),
      directive: s.current_delivery && s.current_delivery.directive,
      payload: encode_payload(s.cargo.payload),
      picked_at: s.current_delivery && s.current_delivery.picked_at,
      deliveries: s.deliveries,
      delivered_at: receipt && receipt.delivered_at,
      receipt_pickup: receipt && receipt.picked_at
    }
  end

  defp encode_payload(nil), do: nil
  defp encode_payload(p), do: %{id: p.id, mass_kg: Mass.to_kg(p.mass)}

  defp encode_worker(a) do
    {v, a} = Map.pop!(a, "vehicle")

    Map.merge(a, %{
      "fuel_g" => Mass.to_grams(Vehicle.fuel(v)),
      "burn_g" => Mass.to_grams(v.burned)
    })
  end

  defp decode!(%{"version" => 1, "world" => w}) do
    stock = Map.fetch!(w, "tank")

    tank = %{
      Tank.new(Map.fetch!(stock, "fuel_kg"), Map.fetch!(stock, "capacity_kg"))
      | id: Map.fetch!(stock, "id"),
        owner: Map.fetch!(stock, "owner")
    }

    a = %Argosy{
      tank: tank,
      gauge: fields!(w["gauge"], [:fuel_kg, :at]),
      delivered: Mass.kg(w["delivered_kg"]),
      batch: count!(w, "batch"),
      departures: count!(w, "departures"),
      raw_ice: Map.get(w, "raw_ice", %{}),
      stern: w["stern"]
    }

    trays_b = trays(w["post_b"] || %{}, &payload/1)

    %Universe{
      at: Map.fetch!(w, "at"),
      argosy: a,
      expedition: Map.get(w, "expedition", %{}),
      flight: decode_flight(w["flight"]),
      post_a: trays(w["post_a"] || %{}, &payload/1),
      post_b: trays_b,
      skiffs: Enum.map(w["skiffs"], &decode_ship(&1, trays_b)),
      relief: Loom.RimVisit.restore(w["relief"]),
      fuel_net: if(w["fuel_net"], do: Loom.FuelNet.restore(w["fuel_net"])),
      tanker_clearance: Loom.TankerClearance.restore(w["tanker_clearance"]),
      tankers: restore_fleet(w),
      air: Loom.Radio.restore(Map.get(w, "air", %{})),
      radio: Enum.map(w["radio"], &fields!(&1, [:at, :from, :skiff_id, :text])),
      rim_drones:
        Map.new(Map.get(w, "rim_drones", %{}), fn {k, v} ->
          {String.to_integer(k), Loom.RimDrone.restore(String.to_integer(k), v)}
        end),
      maintenance: trays(w["maintenance"] || %{}, &decode_worker/1)
    }
    |> Loom.TankerClearance.validate!()
    |> Post.dispatch()
  end

  defp decode!(_), do: raise(ArgumentError, "unsupported Loom snapshot format")

  # Older watches never recorded when flight stopped. Keep that unknown.
  defp decode_flight(nil), do: nil
  defp decode_flight("flying"), do: :flying
  defp decode_flight(at) when is_integer(at), do: {:held, at}

  # A missing legacy counter can have a default. Never repair a corrupt ledger by rounding or clamping it.
  defp count!(row, key) do
    case Map.fetch!(row, key) do
      n when is_integer(n) and n >= 0 -> n
      _ -> raise ArgumentError, "expected a nonnegative whole number for #{key}"
    end
  end

  defp decode_ship(row, trays_b) do
    base = Skiff.new(row["id"])

    vehicle =
      Vehicle.new(
        Mass.kg(Map.get(row, "dry_mass_kg", Mass.to_kg(base.vehicle.dry_mass))),
        FuelTank.new(base.vehicle.tank.capacity, Mass.kg(row["fuel_kg"])),
        Mass.grams(Map.get(row, "burned_g", 0))
      )

    activity = activity(row)
    lane = row["last_bay"]
    approach = row["rack_approach"] || lane || base.pilot.rack_approach

    unless approach in 1..6 and (is_nil(lane) or lane in 1..6),
      do: raise(ArgumentError, "invalid pilot lane")

    fill =
      Map.get(
        row,
        "last_fill_g",
        if(!Map.get(activity, :transfer) and (row["loaded_g"] || 0) > 0, do: row["loaded_g"])
      )

    pilot = %Skiff.Pilot{
      rack_approach: approach,
      last_berth: lane,
      last_fill: fill && Mass.grams(fill)
    }

    last =
      if row["delivered_at"] do
        parcel = Map.fetch!(trays_b, to_string(base.id))

        %Delivery.Receipt{
          payload_id: parcel.id,
          delivered_at: row["delivered_at"],
          picked_at: row["receipt_pickup"]
        }
      end

    ship = %{
      base
      | activity: activity,
        vehicle: vehicle,
        pilot: pilot,
        deliveries: count!(Map.put_new(row, "deliveries", 0), "deliveries"),
        last_receipt: last
    }

    manifest(ship, row)
  end

  defp manifest(s, %{"directive" => order} = row) when is_map(order) do
    directive = struct!(Directive, fields!(order, [:id, :payload_id, :pickup, :destination]))
    cargo = payload(row["payload"])

    if (cargo && cargo.id != directive.payload_id) || is_nil(cargo) != is_nil(row["picked_at"]),
      do: raise(ArgumentError, "inconsistent parcel custody")

    %{
      s
      | current_delivery: %Delivery{directive: directive, picked_at: row["picked_at"]},
        cargo: %CargoHold{payload: cargo}
    }
  end

  # First-generation watches had a pickup timestamp but no manifest.
  defp manifest(s, %{"picked_at" => t}) when is_integer(t) do
    n = "#{s.id}-#{Post.serial(s) |> Integer.to_string() |> String.pad_leading(4, "0")}"
    p = %Payload{id: "P" <> n, mass: Mass.kg(12)}
    d = %Directive{id: "D" <> n, payload_id: p.id, pickup: "A", destination: "B"}
    %{s | current_delivery: %Delivery{directive: d, picked_at: t}, cargo: %CargoHold{payload: p}}
  end

  defp manifest(s, _), do: s

  defp activity(%{"phase" => "on_route", "due_at" => due}), do: %Loom.MailRun{due_at: due}

  defp activity(row) do
    request = Refueling.request(row["requested_at"])

    visit =
      case row["phase"] do
        "waiting" ->
          request

        "approaching" ->
          Refueling.reserve(request, row["hangar_id"])

        phase when phase in ["fueling", "departing"] ->
          stamp = row["pump_at"]

          request
          |> Refueling.reserve(row["hangar_id"])
          |> Refueling.connect(stamp)
          |> Refueling.record(
            Mass.grams(Map.get(row, "loaded_g", 0)),
            stamp,
            phase == "departing"
          )

        _ ->
          raise ArgumentError, "invalid refueling phase"
      end

    %{visit | due_at: Map.fetch!(row, "due_at")}
  end

  defp decode_worker(a) do
    vehicle = Maintenance.vehicle(a["id"], a["fuel_g"], a["burn_g"])
    a |> Map.drop(["fuel_g", "burn_g"]) |> Map.put("vehicle", vehicle)
  end

  defp payload(nil), do: nil
  defp payload(p), do: %Payload{id: Map.fetch!(p, "id"), mass: Mass.kg(p["mass_kg"])}
  defp trays(items, convert), do: Map.new(items, fn {id, item} -> {id, convert.(item)} end)

  defp fields!(data, keys),
    do: Map.new(keys, fn k -> {k, Map.fetch!(data, Atom.to_string(k))} end)

  defp restore_fleet(%{"fuel_net" => n, "tankers" => [a, b]}) when is_map(n) do
    [%{id: 1} = keel, %{id: 2} = fork] = Enum.map([a, b], &Loom.Tanker.restore/1)
    %{1 => keel, 2 => fork}
  end

  defp restore_fleet(w) do
    true = is_nil(w["fuel_net"]) and w["tankers"] in [nil, []]
    %{}
  end
end
