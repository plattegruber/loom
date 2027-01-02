defmodule Loom.Flight do
  @moduledoc "Loom owns the berth ledger. The assigned Unreal body proves contact and clearance."
  alias Loom.{Argosy, Mass, Post, Skiff, Watch}
  @behaviour ActorSync.Host
  use GenServer

  def linked, do: linked(status())
  def linked(nil), do: nil
  def linked(status), do: Enum.count(status.owners, fn {_, v} -> v == :physics end)

  def status do
    if Process.whereis(Loom.Sync) do
      try do
        ActorSync.status(Loom.Sync)
      catch
        :exit, _ -> nil
      end
    end
  end

  require Logger
  def observe(:fallback, reason), do: Logger.warning("Flight grants held: #{inspect(reason)}")
  def observe(:reject, reason), do: Logger.warning("Flight refused: #{inspect(reason)}")
  def observe(_, _), do: :ok

  def children(nil), do: []

  def children(key) do
    args = %{"visit" => :string}
    store = Application.fetch_env!(:loom, :snapshot) <> ".flight"

    opts = [
      name: Loom.Sync,
      world: "argosy",
      key: key,
      port: 14471,
      # Physics runs locally at frame rate. Each group sample is a durable write.
      interval: 250,
      lease: 12_000,
      observe: &__MODULE__.observe/2,
      host: __MODULE__,
      store: store,
      transport: :tls_tunnel,
      types: %{
        "dredger" => %{
          version: 3,
          binding: :spawn_if_missing,
          fields: [
            {"dispatch", :string, :elixir},
            {"meter", :double, :unreal_while_granted},
            {"fragment", :string, :unreal_while_granted},
            {"sail", :string, :unreal_while_granted}
          ],
          events:
            Map.new(~w(on_station lane_open aligned released through clear service), &{&1, args})
        },
        "works" => %{
          version: 1,
          binding: :spawn_if_missing,
          fields: [
            {"order", :string, :elixir},
            {"meter", :double, :unreal_while_granted},
            {"main", :double, :unreal_while_granted}
          ],
          events: %{"reached" => args}
        },
        "skiff" => %{
          version: 2,
          binding: :spawn_if_missing,
          fields: [{"visit", :string, :elixir}, {"meter", :double, :unreal_while_granted}],
          events: %{
            "docked" => args,
            "lane_clear" => args,
            "collected" => args,
            "delivered" => args
          }
        }
      }
    ]

    opts = Keyword.update!(opts, :types, &Map.merge(&1, Loom.UniverseHost.types()))

    services = [
      %{id: ActorSync, start: {__MODULE__, :open_sync, [opts]}, type: :supervisor},
      {Loom.Return, []},
      {__MODULE__, []}
    ]

    if System.get_env("FLY_MACHINE_ID"), do: services ++ [Loom.FlightPort], else: services
  end

  def open_sync(opts) do
    steps = %{
      {"skiff", 1} => {:defaults, %{"meter" => 0.0}},
      {"dredger", 1} => {:defaults, %{"fragment" => "gripped"}},
      {"dredger", 2} => {:defaults, %{"sail" => "0,0,0,0,0,0"}}
    }

    # Load the schema atoms before decoding an existing store in safe mode.
    Code.ensure_loaded!(ActorSync.World)
    file = opts[:store]

    if Loom.Checkpoint.present?(file) do
      d = load(file)

      if Enum.any?(d.entities, fn {_, e} ->
           e["schema"] < opts[:types][e["type"]].version
         end) do
        backup = if d.entities["dredger-07"], do: ".before-sail", else: ".before-meter"
        unless File.exists?(file <> backup), do: File.cp!(file, file <> backup)
        # A terminated older process may have left outstanding leases. Recover using
        # the previous contract alone before the offline migration. No clients accepted.
        if map_size(Map.get(d, :grants, %{})) > 0 do
          v1 = %{opts[:types]["skiff"] | version: 1, fields: [{"visit", :string, :elixir}]}

          prior =
            Enum.reduce(d.entities, opts[:types], fn
              {_, %{"type" => "dredger", "schema" => 1}}, types ->
                Map.put(types, "dredger", %{
                  opts[:types]["dredger"]
                  | version: 1,
                    fields: Enum.take(opts[:types]["dredger"].fields, 2),
                    events: Map.take(opts[:types]["dredger"].events, ["on_station"])
                })

              {_, %{"type" => "dredger", "schema" => 2}}, types ->
                Map.put(types, "dredger", %{
                  opts[:types]["dredger"]
                  | version: 2,
                    fields: Enum.take(opts[:types]["dredger"].fields, 3)
                })

              {_, %{"type" => "skiff", "schema" => 1}}, types ->
                Map.put(types, "skiff", v1)

              _, types ->
                types
            end)

          old = Keyword.merge(opts, types: prior, port: 0)
          {:ok, pid} = ActorSync.World.start_link(old)
          GenServer.stop(pid)
        end

        {:ok, _} = ActorSync.migrate(opts, steps)
        {:ok, _} = ActorSync.migrate(opts, steps, :commit)
      end
    end

    ActorSync.start_link(Keyword.put(opts, :host, Loom.UniverseHost))
  end

  @doc """
  Remember when Unreal last held any body. Only a flight this watch has seen can end.
  Until then the time stays unknown.
  """
  @spec witness(Loom.Universe.t(), boolean(), integer()) :: Loom.Universe.t()
  def witness(world, true, _), do: %{world | flight: :flying}
  def witness(%{flight: :flying} = world, false, now), do: %{world | flight: {:held, now}}
  def witness(world, false, _), do: world

  def hold(world) do
    ships =
      Enum.map(world.skiffs, fn
        %{activity: %{phase: p}} = s when p in [:approaching, :departing, :on_route] ->
          put_in(s.activity.due_at, nil)

        s ->
          s
      end)

    %{world | skiffs: ships}
  end

  def advance(world, now) do
    pumped = world |> Loom.Propellant.advance(now) |> Loom.Maintenance.advance(now)
    w = Loom.Refinery.advance(pumped, now)
    if w.argosy.batch == pumped.argosy.batch, do: w, else: w |> Argosy.assign_hangars() |> hold()
  end

  def id(n), do: "skiff-" <> String.pad_leading(to_string(n), 2, "0")
  # Keep the v2 transport fields and the original nine telemetry positions.
  defp route(s), do: [s.id, s.activity.phase, Skiff.berth(s) || 0, Skiff.requested_at(s) || 0]
  defp job(s), do: [Post.serial(s), if(Post.loaded?(s), do: 1, else: 0), Post.rack_approach(s)]
  def visit(s), do: Enum.join(route(s) ++ job(s), "/")

  defp fields(s, w),
    do: %{
      "visit" =>
        Enum.join(
          route(s) ++
            [
              Loom.Tank.stock_kg(w.argosy.tank),
              Mass.to_kg(Loom.Vehicle.fuel(s.vehicle)),
              s.activity.due_at || 0,
              w.argosy.batch,
              Mass.to_grams(s.vehicle.burned)
            ] ++
            job(s) ++
            [
              Mass.to_kg(Post.parcel(w, s).mass),
              Mass.to_kg(s.vehicle.dry_mass),
              Post.label(s),
              s.current_delivery.directive.id,
              Post.stop(s)
            ],
          "/"
        )
    }

  def settle(w, tag, event, now) do
    case Enum.find(w.skiffs, &(visit(&1) == tag)) do
      %{activity: %Loom.MailRun{}} = ship ->
        Post.settle(w, ship, event, now)

      %{activity: %Loom.Refueling{phase: phase, reservation: %{hangar_id: h}}} = ship
      when is_integer(h) and
             ((event == "docked" and phase == :approaching) or
                (event == "lane_clear" and phase == :departing)) ->
        if event == "docked" do
          {:ok, Loom.Propellant.contact(w, ship, now)}
        else
          away = Skiff.clear_lane(ship)

          next =
            put_in(%{w | at: now}.argosy.departures, w.argosy.departures + 1)
            |> Loom.Universe.replace(away)
            |> Loom.Universe.transmit(
              ship.id,
              "Skiff #{ship.id}",
              "Clear of H#{h}. #{Post.label(away)} · #{Post.task(away)}."
            )
            |> Argosy.assign_hangars()
            |> hold()
            |> advance(now)

          {:ok, next}
        end

      _ ->
        :hold
    end
  end

  def seat(h) do
    sign = if h <= 3, do: 1, else: -1
    {if(sign == 1, do: 0, else: -182), -208 * rem(h - 1, 3), sign}
  end

  defp initial(s, w, now) do
    queued = Enum.find_index(Loom.BerthRegister.queue(w.skiffs), &(&1.id == s.id))
    occupied = Enum.count(w.skiffs, &is_integer(Skiff.berth(&1)))
    rank = if queued, do: occupied + queued, else: 0
    h = Skiff.berth(s) || rem(rank, 6) + 1
    {x, y, sign} = seat(h)
    at_bay = s.activity.phase in [:fueling, :departing]

    distance =
      cond do
        at_bay -> 0
        s.activity.phase == :on_route -> 175 + s.id * 15
        rank >= 6 -> 119
        true -> 65
      end

    offset = if rank >= 6 && !at_bay, do: 30, else: 0
    q = if sign == 1, do: [0, 0, 1, 0], else: [0, 0, 0, 1]

    motion = %{
      "at" => now,
      "frame" => "world",
      "origin" => 0,
      "p" => [x + sign * (3.96 + distance), y - 3.38 + offset, -0.16],
      "v" => [0, 0, 0],
      "q" => q,
      "w" => [0, 0, 0],
      "sleeping" => false
    }

    key = id(s.id)

    {key,
     %{
       "entity_id" => key,
       "type" => "skiff",
       "schema" => 2,
       "group" => key,
       "rev" => 0,
       "binding" => "spawn_if_missing",
       "fields" => Map.put(fields(s, w), "meter", Mass.to_grams(s.vehicle.burned) / 1000),
       "motion" => motion
     }}
  end

  @impl ActorSync.Host
  def load(file) do
    Loom.Checkpoint.read(
      file,
      fn bytes ->
        {term, used} = :erlang.binary_to_term(bytes, [:safe, :used])
        true = used == byte_size(bytes) and is_map(term)
        term
      end,
      fn ->
        now = System.system_time(:millisecond)
        w = Watch.read()
        %{entities: Map.new(w.skiffs, &initial(&1, w, now))}
      end
    )
  end

  @impl ActorSync.Host
  def save(path, d) do
    File.write!(path <> ".tmp", :erlang.term_to_binary(d), [:sync])
    File.rename!(path <> ".tmp", path)
  end

  @impl ActorSync.Host
  def advance(e, now, _), do: update_in(e, ["motion", "at"], &max(now, &1))

  @impl ActorSync.Host
  def report(
        d,
        %{"entity_id" => k, "name" => "reached", "at" => at, "args" => %{"visit" => tag}},
        :live
      ) do
    row = d.entities[k]

    ok =
      row && row["type"] == "works" && match?(%{seq: seq} when seq > 0, d.grants[k]) &&
        abs(at - row["motion"]["at"]) <= 700

    result =
      if ok, do: GenServer.call(Watch, {:works, k, tag, row["motion"], d.entities}), else: :hold

    {d, to_string(result)}
  end

  def report(
        d,
        %{
          "entity_id" => "dredger-07" <> _ = key,
          "name" => "service",
          "args" => %{"visit" => tag},
          "at" => at
        },
        :live
      ) do
    row = d.entities[key]
    m = row["motion"]
    parts = String.split(row["fields"]["dispatch"], "/")
    visit = hd(parts)
    step = Enum.at(parts, 8, "request")

    ok =
      Enum.at(parts, 6) == "clear" and tag == visit <> "/" <> step and
        match?(%{seq: seq} when seq > 0, d.grants[key]) and abs(at - m["at"]) <= 700

    result = if ok, do: GenServer.call(Watch, {:service, visit, step, m}), else: :hold
    {d, to_string(result)}
  end

  def report(d, %{"entity_id" => "dredger-07" <> _} = msg, mode),
    do: Loom.Return.report(d, msg, mode)

  def report(
        d,
        %{"entity_id" => key, "name" => name, "at" => at, "args" => %{"visit" => tag}},
        :live
      ) do
    e = d.entities[key]
    m = e["motion"]
    [x, y, z] = m["p"]
    [vx, vy, vz] = m["v"]
    :ok = GenServer.call(Watch, readings(d.entities))
    ship = Enum.find(Watch.read().skiffs, &(id(&1.id) == key))
    {sx, sy, sign} = seat(Skiff.berth(ship) || 1)
    out = (x - sx) * sign
    [_, _, qz, qw] = m["q"]
    aligned = if sign == 1, do: abs(qz) > 0.9999, else: abs(qw) > 0.9999
    inside = abs(out - 3.96) < 0.16 and vx * vx + vy * vy + vz * vz < 0.01
    outside = out - 5.6 > 48 and sign * vx >= 0

    quay =
      is_integer(Skiff.berth(ship)) and aligned and abs(y - sy + 3.38) < 0.16 and
        abs(z + 0.16) < 0.16 and
        ((name == "docked" and inside) or (name == "lane_clear" and outside))

    ok =
      d.grants[key].seq > 0 and abs(at - m["at"]) <= 700 and tag == visit(ship) and
        (quay or Post.contact?(ship, name, m))

    result = if ok, do: GenServer.call(Watch, {:flight, tag, name}), else: :hold
    {d, to_string(result)}
  end

  def report(d, _, _), do: {d, "hold"}

  # Never call back into the sync server from the watch. On restart the durable
  # watch wins, including the gap between a saved transfer and a lost receipt.
  defp readings(entities) do
    # The antenna sits at the centre of Argosy in the fixed quay frame.
    positions =
      for {"skiff-" <> n, %{"motion" => %{"p" => [x, y, z] = p}}} <- entities,
          is_number(x) and is_number(y) and is_number(z),
          into: %{0 => [-91, -208, 0]} do
        {String.to_integer(n), p}
      end

    {:meters, meters(entities), positions}
  end

  defp meters(entities) do
    for {"skiff-" <> n, %{"fields" => %{"meter" => total}}} <- entities,
        is_number(total) and total >= 0,
        into: %{} do
      {String.to_integer(n), Loom.Propellant.grams(total)}
    end
  end

  def start_link(_), do: GenServer.start_link(__MODULE__, nil, name: __MODULE__)
  def pop_dredger, do: GenServer.call(__MODULE__, :pop_dredger)
  @impl GenServer
  def init(_),
    do:
      (
        Process.send_after(self(), :arrival_draw, Loom.Inbound.interval())
        Loom.Chart.start()
        Loom.Pace.start()

        :ok = GenServer.call(Watch, :close_proof_rack)
        send(self(), :publish)
        {:ok, %{}}
      )

  @impl GenServer
  def handle_call(:pop_dredger, _, state), do: {:reply, Loom.Inbound.arrive(), state}

  @impl GenServer
  def handle_info(:arrival_draw, state) do
    if Loom.Inbound.arrives?(:rand.uniform()), do: Loom.Inbound.arrive()
    Process.send_after(self(), :arrival_draw, Loom.Inbound.interval())
    {:noreply, state}
  end

  def handle_info(:publish, last) do
    state = ActorSync.status(Loom.Sync)
    Loom.Chart.sample(state, System.system_time(:second))
    :ok = GenServer.call(Watch, {:flying, linked(state) > 0})
    :ok = GenServer.call(Watch, {:works_meters, state.entities})
    :ok = GenServer.call(Watch, readings(state.entities))
    w = Watch.read()
    Loom.Pace.sample(w, state, System.system_time(:second))

    if w.argosy.stern do
      case Loom.Return.survey(state) do
        %{phase: phase, visit: tag, ice: ice} when phase != "approach" ->
          :ok = GenServer.call(Watch, {:stern_stage, tag, phase, ice})

        _ ->
          :ok
      end
    end

    now = Map.new(w.skiffs, fn s -> {id(s.id), fields(s, w)} end)

    # Only release a proof-rack proxy after its physics grant has ended.
    # The ledger stays in the watch. Ring Eight uses its own workfront grant.
    for k <- Loom.Maintenance.keys(),
        state.owners[k] == :host,
        match?(%{"type" => "works"}, state.entities[k]) do
      ActorSync.delete(Loom.Sync, k)
    end

    # The register survives a crash between a stock write and publication.
    # Rebuild the mirror from the committed amount, never from a timer in UE.
    w = Loom.Beam.publish(state, w)
    tug_key = Loom.Return.key(state.entities)

    if Loom.Service.get(w) && state.entities[tug_key] && w.expedition["step"] != "away" do
      dispatch = state.entities[tug_key]["fields"]["dispatch"]
      base = dispatch |> String.split("/") |> Enum.take(8) |> Enum.join("/")
      updated = base <> Loom.Service.suffix(w) <> Loom.Beam.suffix(w)

      if updated != dispatch,
        do: :ok = ActorSync.put_fields(Loom.Sync, tug_key, %{"dispatch" => updated})
    end

    for {key, val} <- now, last[key] != val, do: :ok = ActorSync.put_fields(Loom.Sync, key, val)
    Process.send_after(self(), :publish, 500)
    {:noreply, now}
  end
end
