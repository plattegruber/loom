defmodule Loom.ActorLog do
  @moduledoc """
  A bounded diagnostic journal next to the watch checkpoint. The serialized
  Watch is its only writer. Observe decisions and handoffs after commit,
  never every physics sample. A failed append cannot undo a committed event.
  """
  require Logger
  alias Loom.{Flight, Mass, Radio, RingLine, Skiff, Vehicle}
  @limit 8 * 1024 * 1024

  @spec path(String.t()) :: String.t()
  def path(snapshot), do: snapshot <> ".actors.jsonl"

  @doc "Print recent events involving this actor on the running node's private console."
  def tail(id, count \\ 30) do
    Application.fetch_env!(:loom, :snapshot)
    |> recent(id, count)
    |> Enum.each(&IO.puts(Jason.encode!(&1)))
  end

  @doc "Read both generations in file order, tolerating a concurrent append or rotation."
  def recent(snapshot, id, count) when is_binary(id) and count in 1..500 do
    p = path(snapshot)

    [p <> ".1", p]
    |> Enum.reduce(:queue.new(), fn file, acc ->
      case File.open(file, [:read, :binary], fn io ->
             Enum.reduce(IO.binstream(io, :line), acc, fn line, q ->
               with {:ok, %{"actor_id" => actor} = row} <- Jason.decode(line),
                    true <- actor == id or row["peer_id"] == id do
                 :queue.in(row, if(:queue.len(q) == count, do: :queue.drop(q), else: q))
               else
                 _ -> q
               end
             end)
           end) do
        {:ok, q} -> q
        {:error, :enoent} -> acc
        {:error, reason} -> raise File.Error, reason: reason, action: "read", path: file
      end
    end)
    |> :queue.to_list()
  end

  def record(snapshot, before, after_commit, at \\ nil) do
    safely(fn -> append(snapshot, at || after_commit.at, changes(before, after_commit)) end)
  end

  def installed(snapshot, receipts) do
    safely(fn ->
      rows =
        for {{bay, op}, at} <- Enum.sort(receipts),
            do: event(RingLine.id(), :installed, %{at: at, pitch: bay, operation: op})

      append(snapshot, nil, rows)
    end)
  end

  defp safely(f) do
    f.()
  rescue
    e ->
      # Log once per minute if the volume is full. Never retry a world update.
      now = System.monotonic_time(:second)

      if now >= Process.get({__MODULE__, :warn}, now) do
        Logger.warning("Actor log unavailable (#{inspect(e.__struct__)})")
        Process.put({__MODULE__, :warn}, now + 60)
      end

      :ok
  end

  defp append(_, _, []), do: :ok

  defp append(snapshot, at, events) do
    p = path(snapshot)
    time = DateTime.utc_now() |> DateTime.to_iso8601()

    data =
      Enum.map(events, fn row ->
        [
          Jason.encode_to_iodata!(row |> Map.put_new(:at, at) |> Map.put(:recorded_at, time)),
          "\n"
        ]
      end)

    case File.stat(p) do
      {:ok, stat} ->
        if stat.size + IO.iodata_length(data) > @limit, do: File.rename!(p, p <> ".1")

      {:error, :enoent} ->
        :ok

      {:error, why} ->
        raise File.Error, reason: why, action: "stat", path: p
    end

    File.write!(p, data, [:append])
  end

  defp event(id, kind, attrs), do: Map.merge(attrs, %{actor_id: id, event: kind})
  defp grams(v), do: Mass.to_grams(Vehicle.fuel(v))
  defp tanker(n), do: "tanker-#{n}"
  defp drone(n), do: "dt-#{n}"
  defp peer(_, 0), do: "argosy"
  defp peer(_, id) when id >= 8101, do: drone(id)
  defp peer(:quay, id), do: Flight.id(id)
  defp peer(_, id), do: tanker(id)

  defp changes(a, b) do
    skiffs(a, b) ++
      workers(a, b) ++
      suppliers(a, b) ++
      transfers(a, b) ++
      decisions(a, b) ++
      calls(:quay, a.air, b.air) ++
      calls(:fuel, a.fuel_net && a.fuel_net.air, b.fuel_net && b.fuel_net.air) ++
      calls(
        :h01,
        a.tanker_clearance && a.tanker_clearance.air,
        b.tanker_clearance && b.tanker_clearance.air
      ) ++
      refinery(a, b)
  end

  defp skiffs(a, b) do
    old = Map.new(a.skiffs, &{&1.id, &1})

    for s <- b.skiffs, p <- [old[s.id]], is_nil(p) or assignment(p) != assignment(s) do
      d = s.current_delivery && s.current_delivery.directive

      event(Flight.id(s.id), :activity, %{
        phase: s.activity.phase,
        berth: Skiff.berth(s),
        delivery: d && d.id,
        payload: d && d.payload_id,
        carrying: s.cargo.payload != nil,
        completed: s.deliveries,
        fuel_g: grams(s.vehicle)
      })
    end
  end

  defp assignment(s), do: {s.activity.phase, Skiff.berth(s), s.current_delivery, s.deliveries}

  defp workers(a, b) do
    drones =
      for {id, d} <- Enum.sort(b.rim_drones),
          prev <- [a.rim_drones[id]],
          !prev or {prev.state, prev.duty} != {d.state, d.duty} do
        event(drone(id), :duty, %{
          phase: d.state,
          from: prev && prev.state,
          duty: d.duty,
          ticket: if(b.fuel_net && b.fuel_net.id == id, do: b.fuel_net.ref),
          fuel_g: grams(d.vehicle),
          burn_g: Mass.to_grams(d.vehicle.burned)
        })
      end

    crew =
      for {id, m} <- Enum.sort(b.maintenance),
          p <- [a.maintenance[id]],
          {p["step"], p["seq"]} != {m["step"], m["seq"]} do
        event(id, :maintenance, %{phase: m["step"], from: p["step"], visit: m["seq"]})
      end

    drones ++ crew
  end

  defp suppliers(a, b) do
    for {id, s} <- Enum.sort(b.tankers),
        prev <- [a.tankers[id]],
        !prev or {prev.mode, prev.leg} != {s.mode, s.leg} or
          (a.relief && a.relief.active && prev.cargo != s.cargo &&
             b.rim_drones[a.relief.active].state == :departing) do
      event(tanker(id), :tanker, %{
        cycle: s.cycle,
        burn_g: Mass.to_grams(s.vehicle.burned),
        phase: s.mode,
        leg: s.leg,
        from: prev && prev.mode,
        cargo_g: Mass.to_grams(s.cargo.remaining),
        fuel_g: grams(s.vehicle),
        paid_s: s.paid_s
      })
    end
  end

  # One receipt per paid interval. Read both meters so an outbound burn or
  # a lift assignment cannot be mistaken for a credit.
  defp transfers(a, b) do
    tankers =
      for {id, s} <- Enum.sort(b.tankers),
          old = a.tankers[id],
          s.paid_s > old.paid_s do
        pilot = grams(s.vehicle) - grams(old.vehicle)
        cargo = Mass.to_grams(s.cargo.remaining) - Mass.to_grams(old.cargo.remaining)

        event("argosy", :transfer, %{
          peer_id: tanker(id),
          berth: 1,
          cycle: s.cycle,
          paid_s: s.paid_s,
          amount_g: pilot + cargo,
          pilot_g: pilot,
          cargo_g: cargo
        })
      end

    drones =
      for {id, d} <- Enum.sort(b.rim_drones),
          old = a.rim_drones[id],
          old.state == :fueling,
          g = grams(d.vehicle) - grams(old.vehicle),
          g > 0 do
        net = a.fuel_net
        provider = if net && net.id == id, do: net.choice || 0, else: 0

        event(peer(:fuel, provider), :transfer, %{
          peer_id: drone(id),
          berth: if(provider == 0, do: 2),
          ticket: if(net && net.id == id, do: net.ref),
          amount_g: g
        })
      end

    tankers ++ drones
  end

  defp decisions(a, b) do
    n = b.fuel_net

    if n && n.id && (!a.fuel_net || {a.fuel_net.ref, a.fuel_net.phase} != {n.ref, n.phase}) do
      provider = n.choice || n.selected

      [
        event(drone(n.id), :fuel_decision, %{
          ticket: n.ref,
          phase: n.phase,
          reason: n.reason,
          provider: provider && peer(:fuel, provider),
          heard: Enum.map(Enum.sort(Map.keys(n.offers)), &peer(:fuel, &1))
        })
      ]
    else
      []
    end
  end

  defp calls(_, _, nil), do: []
  defp calls(_, air, air), do: []

  defp calls(net, prev, air) do
    old = if prev, do: MapSet.new(prev.history, & &1.seq), else: MapSet.new()

    for tx <- Enum.reverse(air.history), not MapSet.member?(old, tx.seq) do
      {from, to, ticket} =
        case tx do
          %Radio.Call{} -> {tx.from, tx.to, tx.ref}
          %Radio.Transmission{kind: k} when k in [:request, :readback] -> {tx.ship, 0, nil}
          _ -> {0, tx.ship, nil}
        end

      event(peer(net, from), :radio, %{
        peer_id: peer(net, to),
        net: net,
        seq: tx.seq,
        kind: tx.kind,
        ticket: ticket,
        at: tx.finish,
        duration_s: tx.finish - tx.start
      })
    end
  end

  defp refinery(a, b) do
    left = a.argosy
    right = b.argosy
    slot = right.stern

    visits =
      if slot && slot != left.stern do
        id =
          case slot["visit"] do
            "D07-0001" -> "dredger-07"
            "D07-" <> seq -> "dredger-07-" <> seq
            _ -> "argosy"
          end

        [event(id, :stern, %{visit: slot["visit"], phase: slot["phase"] || "reserved"})]
      else
        []
      end

    lots =
      for {id, ice} <- right.raw_ice,
          ice["state"] != left.raw_ice[id]["state"],
          do: event("argosy", :refinery, %{lot: id, phase: ice["state"], visit: ice["visit"]})

    visits ++ lots
  end
end
