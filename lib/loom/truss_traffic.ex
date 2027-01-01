defmodule Loom.TrussTraffic do
  @moduledoc """
  A shared 7A controller. Each bed keeps a load until the installed carrier
  comes home. The throat is leased only from grant to physical clearance.
  """
  alias Loom.Radio
  alias Loom.Radio.{Frequency, Receiver}
  alias Loom.TrussDispatch.Truss

  defmodule Job do
    @enforce_keys [:load, :lane]
    defstruct [:load, :lane, stage: :request]
  end

  defstruct [:air, :crossing, jobs: %{}]
  @foreman 7100
  @traffic 7103
  @beds %{1 => 18, 22 => 16}
  @stations %{1 => {7101, 7102}, 22 => {7111, 7112}}
  @labels %{
    request: "Requesting a truss",
    offer: "Calling the crew",
    ack: "Confirming the crew",
    pickup: "Engaging the carrier",
    loaded: "Lifting clear",
    asking: "Requesting 7A",
    waiting: "Holding at the crossing",
    grant: "Issuing clearance",
    readback: "Reading back clearance",
    crossing: "Transiting 7A",
    outbound: "Hauling to Ring Eight",
    installed: "Installed"
  }
  defp channel, do: Frequency.khz(407_125)
  defp rx(id), do: Receiver.tune(id, [channel()])

  defp station(id),
    do:
      %{
        7100 => "Foreman",
        7103 => "7A control",
        7101 => "Bed 18",
        7102 => "Crew 18",
        7111 => "Bed 16",
        7112 => "Crew 16"
      }[id]

  defp exchange(%Job{lane: lane, load: l}, kind) do
    {works, crew} = @stations[lane]

    case kind do
      :request ->
        {@foreman, works, "Bed #{l.bed}, receiving truss for pitch #{l.pitch + 24}."}

      :offer ->
        {works, crew, "Truss #{l.serial} seated. Eight shoes to bed #{l.bed}."}

      :ack ->
        {crew, works, "Bed #{l.bed}, accepting truss #{l.serial}."}

      :asking ->
        {crew, @traffic, "Seven alpha, truss #{l.serial} holding loaded. Request crossing."}

      :grant ->
        {@traffic, crew, "Truss #{l.serial}, seven alpha reserved. Cleared outbound."}

      :readback ->
        {crew, @traffic, "Crossing seven alpha with truss #{l.serial}."}
    end
  end

  defp stage(d, j, s), do: %{d | jobs: Map.put(d.jobs, j.lane, %{j | stage: s})}

  defp say(d, j, kind, t) do
    {from, to, words} = exchange(j, kind)
    air = Radio.call(d.air, rx(from), to, channel(), j.load.serial, kind, words, t)
    stage(%{d | air: air}, j, kind)
  end

  defp deliver(tx, d) do
    with %Job{stage: kind} = j when kind == tx.kind <-
           Enum.find(Map.values(d.jobs), &(&1.load.serial == tx.ref)),
         {from, to, _} <- exchange(j, kind),
         true <- tx.from == from,
         :addressed <- Radio.receive_at(rx(to), tx, tx.finish) do
      case kind do
        :request -> say(d, j, :offer, tx.finish)
        :offer -> say(d, j, :ack, tx.finish)
        :ack -> stage(d, j, :pickup)
        :asking -> stage(d, j, :waiting)
        :grant when d.crossing == tx.ref -> say(d, j, :readback, tx.finish)
        :readback when d.crossing == tx.ref -> stage(d, j, :crossing)
        _ -> d
      end
    else
      _ -> d
    end
  end

  defp listen(d, t) do
    case Radio.take_due(d.air, t) do
      :idle -> d
      {_at, batch, air} -> Enum.reduce(batch, %{d | air: air}, &deliver/2) |> listen(t)
    end
  end

  defp ordered(d), do: Enum.sort_by(Map.values(d.jobs), & &1.load.pitch)
  defp queue(d), do: Enum.reject(ordered(d), &(&1.stage in [:installed, :outbound]))
  # A faster crew must not send its truss down the same bore ahead of the
  # piece on which its joint depends. The pockets have independent stops.
  defp authorize(%{crossing: nil} = d, t) do
    case queue(d) do
      [%Job{stage: :waiting} = j | _] -> say(%{d | crossing: j.load.serial}, j, :grant, t)
      _ -> d
    end
  end

  defp authorize(d, _), do: d

  defp permit(%{stage: :pickup}, _), do: 1
  defp permit(%{stage: s}, _) when s in [:loaded, :asking, :waiting, :grant, :readback], do: 2
  defp permit(%{stage: :crossing}, _), do: 3

  defp permit(%{stage: :outbound, load: l}, line),
    do: if(line.steps[l.pitch - 1] == -1, do: 4, else: 5)

  defp permit(%{stage: :installed}, _), do: 5
  defp permit(_, _), do: 0

  def order(%{traffic: d} = line) do
    Enum.map_join(ordered(d), "", fn j ->
      ";T,#{j.lane},#{j.load.serial},#{j.load.pitch},#{permit(j, line)}"
    end)
  end

  def order(_), do: ""

  defp proof(text, %{lane: lane, load: %{serial: id, pitch: i}}) do
    case Enum.filter(
           String.split(String.replace_prefix(text, "F2|", ""), ";"),
           &String.starts_with?(&1, "T,#{lane},")
         ) do
      ["T," <> s] ->
        case Enum.map(String.split(s, ","), &Integer.parse/1) do
          [{^lane, ""}, {^id, ""}, {^i, ""}, {n, ""}, {m, ""}] when n > 0 and m in 1..3 -> m
          _ -> nil
        end

      _ ->
        nil
    end
  end

  defp physical(d, j, marker, row, t) do
    %{load: %{pitch: i, serial: s}} = j

    case {j.stage, marker, row} do
      {:pickup, 1, {^i, -1, 0, 0, 0, b}} when b > 0 ->
        stage(d, j, :loaded)

      {:loaded, 2, {^i, -1, 0, 0, 0, b}} when b > 0 ->
        say(d, j, :asking, t)

      {:crossing, 3, {^i, -1, p, x, _, b}}
      when d.crossing == s and b > 0 and ((p == 4 and x >= 125_000_000) or p in 5..9) ->
        stage(%{d | crossing: nil}, j, :outbound)

      _ ->
        d
    end
  end

  def observe(%{traffic: d} = line, text, rows, t, service) when is_binary(text) do
    {d, rows} =
      Enum.reduce(ordered(d), {d, rows}, fn j, {acc, rs} ->
        marker = proof(text, j)
        updated = physical(acc, j, marker, rs[j.lane], t)

        valid =
          marker == 3 and permit(j, line) == 5 and
            (j.stage == :outbound or service == {:settled, j.load.pitch})

        {updated, if(valid, do: rs, else: Map.delete(rs, j.lane))}
      end)

    {%{line | traffic: d |> listen(t) |> authorize(t)}, rows}
  end

  def observe(%{traffic: _} = line, _, rows, _, _), do: {line, Map.drop(rows, [1, 22])}

  def observe(line, text, rows, t, service) do
    {line, rows} = Loom.TrussDispatch.observe(line, text, rows, t)
    {line, if(service, do: Map.delete(rows, 1), else: rows)}
  end

  defp finish(line, j) do
    d = line.traffic
    i = j.load.pitch

    cond do
      j.stage == :installed and is_nil(line.runs[j.lane]) ->
        %{line | traffic: %{d | jobs: Map.delete(d.jobs, j.lane)}}

      j.stage == :outbound and Map.has_key?(line.receipts, {i, -1}) ->
        load = %{j.load | installed_at: line.receipts[{i, -1}]}
        archive = Map.put_new(line.works.installed, load.serial, load)

        %{
          line
          | traffic: stage(d, %{j | load: load}, :installed),
            works: %{line.works | installed: archive}
        }

      true ->
        line
    end
  end

  defp assign(line, lane, t, ready) do
    i =
      Enum.find(line.first..(line.first + 24), fn i ->
        line.steps[i] == -1 and {i, -1} not in Map.values(line.runs)
      end)

    if i && i <= 2000 && is_nil(line.runs[lane]) && ready.(lane, i) do
      id = line.works.seq + 1
      j = %Job{lane: lane, load: %Truss{serial: id, pitch: i, bed: @beds[lane]}}

      %{
        line
        | traffic: say(line.traffic, j, :request, t),
          works: %{line.works | seq: id},
          runs: Map.put(line.runs, lane, {i, -1})
      }
    else
      line
    end
  end

  def reconcile(line, text, t, ready) do
    # Drain any W flight, including its refuelling, before switching protocols.
    line =
      if match?(%{stage: :installed}, line[:works]) and is_nil(line.runs[1]) do
        %{line | works: %{line.works | stage: :idle, load: nil}}
      else
        line
      end

    line =
      if is_nil(line[:traffic]) and is_binary(text) and
           "D,2" in String.split(String.replace_prefix(text, "F2|", ""), ";") and
           match?(%{stage: :idle}, line[:works]) and is_nil(line.runs[1]) do
        air =
          Radio.survey(line.works.air, Map.new([7100, 7101, 7102, 7103, 7111, 7112], &{&1, nil}))

        Map.put(line, :traffic, %__MODULE__{air: air})
      else
        line
      end

    if line[:traffic] do
      line = Enum.reduce(ordered(line.traffic), line, &finish(&2, &1))
      line |> assign(1, t, ready) |> assign(22, t, ready)
    else
      Loom.TrussDispatch.reconcile(line, t, &ready.(1, &1))
    end
  end

  # A reboot can occur between committing the pump ledger and journalling V.
  # In that case resume the real visit even when another rack is already home.
  def service_candidate(line, text, relief) do
    active = if relief && relief.active, do: relief.pitch

    Enum.find_value(ordered(line.traffic), fn j ->
      i = j.load.pitch

      if j.stage == :installed and proof(text, j) == 3 and
           (is_nil(active) or active == i) and
           Enum.any?(
             String.split(String.replace_prefix(text, "F2|", ""), ";"),
             &String.starts_with?(&1, "+#{j.lane},#{i},-1,14,0,0,")
           ) do
        {i, j.load.bed}
      end
    end)
  end

  def view(%{traffic: d} = line, t) do
    calls =
      for tx <- Enum.take(Enum.filter(d.air.pending, &(&1.start <= t)) ++ d.air.history, 3),
          do: {station(tx.from), Radio.words(tx, t)}

    jobs =
      for j <- ordered(d) do
        label =
          cond do
            j.stage == :waiting and d.crossing != nil ->
              "Waiting for truss #{d.crossing} to clear"

            j.stage == :waiting ->
              "Waiting for the preceding truss"

            j.stage == :outbound and permit(j, line) == 4 ->
              "Outbound · awaiting preceding joint"

            true ->
              @labels[j.stage]
          end

        %{
          lane: j.lane,
          bed: j.load.bed,
          pitch: j.load.pitch + 24,
          serial: j.load.serial,
          stage: j.stage,
          label: label
        }
      end

    %{jobs: jobs, calls: calls, crossing: d.crossing}
  end

  def view(_, _), do: nil
end
