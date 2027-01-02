defmodule Loom.RingProduction do
  @moduledoc """
  The foreman keeps the site leases and absolute pitch addresses. A grant to
  the workfront covers its work cells together, not one process per shoe.
  Unreal checkpoints each flight in that grant. A parked tool cannot file a
  receipt for a different pitch, even after its screen column has been reused.
  """
  alias Loom.{RingLine, OldTown, TrussDispatch, TrussTraffic}
  @last 2000
  @tools ["Seam welder", "Inspection head", "Pin crew"]
  @stages [
    "Fabricating",
    "Opening the bay",
    "Engaging the shoes",
    "Clearing the door",
    "Outbound through the throat",
    "Crossing to the rim",
    "Braking at the receiver",
    "Closing the joint",
    "Releasing the shoes",
    "Checking the receipt",
    "Backing clear",
    "Returning to the axis",
    "Returning to Old Town",
    "Entering the bay",
    "Crew home"
  ]
  @type pitch :: -23..2000
  @type task :: {pitch(), -1..45}
  @type runs :: %{optional(0..26) => task()}
  def physical(i) when i > 1000, do: i + 500
  def physical(i), do: i
  def span(line), do: line.first..(line.first + 24)
  defp service(0), do: [19]
  defp service(i) when i in [1, 11], do: [20]
  defp service(6), do: [21]
  defp service(i) when i in 16..45, do: [15, 16, 17, 18]
  defp service(i), do: [Enum.find_index(OldTown.sites(), &(&1 == OldTown.factory(i)))]
  defp site(i) when i in [0, 1, 6, 11], do: Enum.at(@tools, List.first(service(i)) - 19)
  defp site(i), do: OldTown.factory(i)
  defp name(-1), do: "Deliver the receiving truss"
  defp name(46), do: "Enclosed"
  defp name(i), do: elem(Enum.at(RingLine.steps(), i), 0)
  defp next(_, 46), do: 46
  defp next(i, n), do: if(RingLine.required?(physical(i), n), do: n, else: next(i, n + 1))

  defp extend(%{first: first} = line) do
    if first + 24 < @last and line.steps[first] == 46 do
      # Older work stays installed. Preserve the acceptance book across reloads.
      steps = line.steps |> Map.delete(first) |> Map.put(first + 25, -1)
      extend(%{line | first: first + 1, steps: steps})
    else
      line
    end
  end

  defp assign(line) do
    occupied = Map.values(line.runs)

    runs =
      Enum.reduce(span(line), line.runs, fn i, runs ->
        k = line.steps[i]

        cond do
          k == 46 or (k == -1 and is_map(line[:works])) or {i, k} in occupied ->
            runs

          k == 5 and is_map(line[:traffic]) ->
            runs

          k == -1 and Map.get(line.steps, i - 1, 46) == -1 ->
            runs

          true ->
            case Enum.find(service(k), &(not Map.has_key?(runs, &1))) do
              nil -> runs
              lane -> Map.put(runs, lane, {i, k})
            end
        end
      end)

    %{line | runs: runs}
  end

  @doc "The 25 cursors, followed by stable crew, pitch and task triples."
  def order(line) do
    slots = Enum.map_join(span(line), ",", &line.steps[&1])
    work = Enum.map_join(Enum.sort(line.runs), ";", fn {lane, {i, k}} -> "#{lane},#{i},#{k}" end)
    extra = if line[:visit], do: ";" <> line.visit, else: ""

    "F2|#{line.first}|#{slots}|#{work}#{extra}#{TrussDispatch.order(line)}#{TrussTraffic.order(line)}#{line[:suppliers]}"
  end

  defp samples("F2|" <> text) do
    Enum.reduce(String.split(text, ";", trim: true), %{}, fn row, acc ->
      {row, base} =
        case row do
          "B" <> r -> {r, 36}
          _ -> {row, 10}
        end

      case Enum.map(String.split(row, ","), &Integer.parse(&1, base)) do
        [{lane, ""}, {i, ""}, {k, ""}, {stage, ""}, {d, ""}, {v, ""}, {burn, ""}]
        when lane in 0..26 and stage in 0..14 and d >= 0 and burn >= 0 ->
          Map.put(acc, lane, {i, k, stage, d, v, burn})

        _ ->
          acc
      end
    end)
  end

  defp samples(_), do: %{}

  defp accept(line, samples, now) do
    Enum.reduce(line.runs, line, fn {lane, {i, k}}, acc ->
      case samples[lane] do
        {^i, ^k, 9, gap, speed, burn}
        when gap <= 1500 and abs(speed) <= 1000 and
               (burn > 0 or lane in 19..21) ->
          if acc.steps[i] == k do
            %{
              acc
              | steps: Map.put(acc.steps, i, next(i, k + 1)),
                receipts: Map.put_new(acc.receipts, {i, k}, now)
            }
          else
            acc
          end

        {^i, ^k, 14, 0, 0, _} ->
          if Map.has_key?(acc.receipts, {i, k}),
            do: %{acc | runs: Map.delete(acc.runs, lane)},
            else: acc

        _ ->
          acc
      end
    end)
  end

  defp phase(_, nil), do: "Awaiting dispatch"
  defp phase(k, {_, _, stage, _, _, _}) when k in [0, 1, 6, 11] and stage < 9, do: name(k)
  defp phase(_, {_, _, stage, _, _, _}), do: Enum.at(@stages, stage)

  # Braking at the receiver, closing the joint or letting go of it.
  defp joining?(k, {_, _, stage, _, _, _}) when k not in [0, 1, 6, 11], do: stage in 6..8
  defp joining?(_, _), do: false

  defp visiting?(v, i, k) when is_binary(v) and k in [-1, 5] do
    case String.split(v, ",") do
      ["V", slot, id, _, _] -> slot == to_string(i) and String.starts_with?(id, "817") == (k == 5)
      _ -> false
    end
  end

  defp visiting?(_, _, _), do: false

  defp service_label(v) do
    case String.split(v, ",") do
      ["V", _, id, mode, _] ->
        task =
          case mode do
            "quoting" -> "Listening for fuel offers"
            "seeking" -> "Approaching the Argosy holding point"
            "calling" -> "Waiting for H02 clearance"
            "approaching" -> "Approaching the fuel arm"
            "fueling" -> "Taking propellant"
            "departing" -> "Clearing the berth"
            "returning" -> "Returning to the carrier"
            _ -> "On propellant duty"
          end

        "DT-01 #{id} · #{task}"

      _ ->
        "Waiting for the truss team"
    end
  end

  @spec observe(map(), map()) :: {map(), map()}
  def observe(saved, status), do: observe(saved, status, nil)

  def observe(saved, status, visit), do: observe(saved, status, visit, fn _ -> true end)

  def observe(saved, status, visit, ready) do
    line = saved |> Map.put_new(:first, -23) |> Map.put_new(:runs, %{})
    id = RingLine.id()
    fields = status.entities[id]["fields"]
    online = status.owners[id] == :physics
    progress = Loom.YardPacket.expand(fields["progress"])
    evidence = samples(progress)

    now = div(status.at, 1000)
    confirmed = online and is_binary(progress) and fields["order"] == order(line)

    line =
      if confirmed do
        {line, rows} = TrussTraffic.observe(line, progress, evidence, now, visit)

        line =
          if String.starts_with?(progress, "F2|D,6;D,7;"),
            do: Map.put(line, :magnet_meters, true),
            else: line

        line = Loom.MagnetWorks.approach(line, rows, progress)
        accept(line, Loom.MagnetWorks.gate(line, rows, progress, visit), now)
      else
        line
      end

    visit =
      case visit do
        {:accounted, _, tag} -> tag
        other -> other
      end

    line = if is_binary(visit), do: Map.put(line, :visit, visit), else: Map.delete(line, :visit)
    line = line |> extend() |> assign()

    check = if is_function(ready, 1), do: fn _, i -> ready.(i) end, else: ready

    line =
      if confirmed, do: TrussTraffic.reconcile(line, progress, now, check), else: line

    line = if confirmed, do: Loom.MagnetWorks.reconcile(line, now), else: line
    magnets = Loom.MagnetWorks.view(line)
    traffic = TrussTraffic.view(line, now)

    truss = TrussDispatch.view(line, now)

    crews =
      Map.new(line.runs, fn {lane, {i, k}} ->
        result =
          case evidence[lane] do
            {^i, ^k, _, _, _, _} = r -> r
            _ -> nil
          end

        job = if traffic, do: Enum.find(traffic.jobs, &(&1.lane == lane))

        {lane,
         %{
           bay: i,
           op: k,
           name: name(k),
           site: site(k),
           joining: joining?(k, result),
           stage:
             cond do
               visiting?(visit, i, k) ->
                 service_label(visit)

               k in [-1, 5] and is_binary(visit) and match?({_, _, 14, 0, 0, _}, result) ->
                 "Home · waiting for the H02 service route"

               job != nil and job.stage not in [:outbound, :installed] ->
                 job.label

               lane == 1 and truss != nil and truss.stage not in [:outbound, :installed] ->
                 truss.label

               true ->
                 phase(k, result)
             end,
           returning: line.steps[i] != k
         }}
      end)

    rows =
      Enum.map(span(line), fn i ->
        k = line.steps[i]
        task = Enum.find_value(crews, fn {_, r} -> if r.bay == i and r.op == k, do: r end)

        %{
          bay: i,
          op: k,
          name: name(k),
          site: site(k),
          running: online and task != nil,
          reason:
            cond do
              not online ->
                "Waiting for Unreal flight authority."

              task ->
                task.stage

              k == 5 && magnets && magnets.current && magnets.current.pitch == i ->
                Loom.MagnetWorks.label(magnets.current.stage)

              k == 5 && magnets ->
                "Waiting for the magnet carrier."

              k == 46 ->
                "Outer skin complete. Field offline until ring closure."

              k == -1 and Map.get(line.steps, i - 1) == -1 ->
                "Waiting for the preceding truss."

              true ->
                "Waiting for the next free crew at this works."
            end
        }
      end)

    queues =
      Enum.reduce(rows, %{}, fn r, acc ->
        Map.update(acc, r.site, [{r.bay, r.op}], &(&1 ++ [{r.bay, r.op}]))
      end)

    {line,
     %{
       magnets: magnets,
       traffic: traffic,
       truss: truss,
       rows: rows,
       receipts: line.receipts,
       online: online,
       queues: queues,
       dispatch: false,
       crews: crews,
       first: line.first,
       magnet: "Ring Eight",
       phase: 11
     }}
  end
end
