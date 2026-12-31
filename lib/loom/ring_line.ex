defmodule Loom.RingLine do
  @moduledoc """
  One outer construction front. Each row has one active fixture at most.
  A row's cursor is its first unaccepted operation. The older rows start with
  surveyed hardware. Only a granted fixture may add new work to that survey.
  """
  @id "r8-front-a"
  @trays ~w(T0 R-3 T1 R-2 T2 R-1 T3 E-1 R0 T4 U-3 R1 T5 U-2 L-3 R2 U-1 R3 L-2 U0 L-1 L0 U1 L1 U2 L2 U3 L3 E1)
  @ops [
         {"Weld the seam", :weld, 84},
         {"Inspect the weld", :survey, 43},
         {"Port bearing bridge", :bridge, 92},
         {"Starboard bearing bridge", :bridge, 92},
         {"Fit the saddle", :rig, 86},
         {"Lower the magnet", :lift, 125},
         {"Secure the retainers", :rig, 58},
         {"Connect both cold lines", :pipe, 76},
         {"Join the power bus", :electric, 65},
         {"Seat the chiller", :plant, 90},
         {"Mount the radiator", :plant, 82},
         {"Test local continuity", :survey, 40},
         {"Close the service plate", :cover, 68},
         {"Fit the access hatch", :cover, 39},
         {"Connect the camp dock", :port, 59},
         {"Seat the dark district", :district, 105},
         {"Fit the cowl frame", :cover, 68}
       ] ++ Enum.map(@trays, &{"Cowl tray " <> &1, :tray, 36})
  @limits %{
    weld: 3,
    survey: 3,
    bridge: 4,
    rig: 3,
    lift: 2,
    pipe: 2,
    electric: 2,
    plant: 3,
    cover: 4,
    port: 2,
    district: 2,
    tray: 14
  }
  @survey [0, 0, 1, 2, 3, 4, 5, 5, 6, 7, 8, 8, 9, 10, 11, 12, 13, 16, 17, 20, 24, 29, 35, 42]
  @done length(@ops)
  @type bay :: -23..1
  @type step :: -1..46
  @type t :: %{
          steps: %{bay() => step()},
          receipts: %{{bay(), step()} => non_neg_integer()},
          held: %{bay() => step()}
        }
  def id, do: @id
  def trays, do: @trays
  def steps, do: @ops
  def total, do: @done

  def initial do
    steps = Map.new(Enum.with_index(@survey), fn {op, i} -> {-i, eligible(-i, op)} end)
    reserve(%{steps: Map.put(steps, 1, -1), receipts: %{}, held: %{}})
  end

  def initial_fields do
    line = initial()

    # Survey the stroke position once at creation. Never re-seed a restored head.
    progress =
      Enum.map_join(schedule(line), ";", fn r ->
        percent = rem((24 + r.bay) * 29, 63)
        "#{r.op},#{div(r.ms * percent, 100)},99999999"
      end)

    %{"order" => order(line), "progress" => progress}
  end

  def required?(i, op) when op in [9, 10], do: rem(i, 4) == 0
  def required?(i, 14), do: rem(i, 6) == 0
  def required?(i, 15), do: rem(i, 3) == 0
  def required?(_, op), do: op in 0..45
  defp eligible(_, @done), do: @done
  defp eligible(i, n), do: if(required?(i, n), do: n, else: eligible(i, n + 1))

  # Preserve a fixture reservation until it reports contact, even when another
  # bay becomes eligible for the same tool. Older work wins unassigned tools.
  defp reserve(line) do
    held = for %{bay: i, op: n, ms: ms} <- schedule(line), ms > 0, into: %{}, do: {i, n}
    %{line | held: held}
  end

  def schedule(line) do
    queue = Enum.sort_by(-23..1, fn i -> {line.held[i] != line.steps[i], i} end)

    {rows, _} =
      Enum.map_reduce(queue, @limits, fn i, pool ->
        op = Map.fetch!(line.steps, i)

        {name, tool, seconds} =
          case op do
            -1 -> {"Waiting for truss clearance", :none, 0}
            @done -> {"Enclosed", :none, 0}
            _ -> Enum.at(@ops, op)
          end

        run = Map.get(pool, tool, 0) > 0
        row = %{bay: i, op: op, name: name, tool: tool, ms: if(run, do: seconds * 1000, else: 0)}
        {row, if(run, do: Map.update!(pool, tool, &(&1 - 1)), else: pool)}
      end)

    Enum.sort_by(rows, & &1.bay)
  end

  def order(line), do: Enum.map_join(schedule(line), ";", fn r -> "#{r.op},#{r.ms}" end)

  defp evidence(progress) do
    rows = String.split(progress, ";")

    if length(rows) == 25 do
      Map.new(Enum.zip(-23..1, rows), fn {i, row} ->
        case String.split(row, ",") |> Enum.map(&Integer.parse/1) do
          [{op, ""}, {ms, ""}, {um, ""}] when op in 0..45 and ms >= 0 and um >= 0 ->
            {i, {op, ms, um}}

          _ ->
            {i, nil}
        end
      end)
    else
      %{}
    end
  end

  @spec observe(t(), map(), boolean()) :: {t(), map()}
  def observe(line, status, clear) do
    data = status.entities[@id]["fields"]
    owner = status.owners[@id] == :physics
    issued = data["order"] == order(line)
    samples = evidence(data["progress"] || "")

    next =
      Enum.reduce(schedule(line), line, fn r, acc ->
        i = r.bay

        case samples[i] do
          {op, ms, um}
          when owner and issued and op == r.op and ms == r.ms and ms > 0 and um <= 1500 ->
            %{
              acc
              | steps: Map.put(acc.steps, i, eligible(i, op + 1)),
                receipts: Map.put_new(acc.receipts, {i, op}, div(status.at, 1000))
            }

          _ ->
            acc
        end
      end)

    next = if clear and next.steps[1] == -1, do: put_in(next.steps[1], 0), else: next
    next = reserve(next)

    rows =
      Enum.map(schedule(next), fn r ->
        elapsed =
          case samples[r.bay] do
            {op, ms, _} when op == r.op and ms <= r.ms -> ms
            _ -> 0
          end

        Map.merge(r, %{
          elapsed: elapsed,
          running: owner and issued and r.ms > 0 and r.op == line.steps[r.bay]
        })
      end)

    {next, %{rows: rows, online: owner, receipts: next.receipts}}
  end
end
