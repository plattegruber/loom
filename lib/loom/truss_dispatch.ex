defmodule Loom.TrussDispatch do
  @moduledoc """
  One factory, one indivisible eight-shoe crew and one exclusive 7A crossing.
  Kept in the foreman's journal. Time can finish a sentence, never a movement.
  """
  alias Loom.Radio
  alias Loom.Radio.{Frequency, Receiver}

  defmodule Truss do
    @enforce_keys [:serial, :pitch]
    defstruct [:serial, :pitch, :installed_at, bed: 18]
  end

  defstruct [:load, :air, :crossing, seq: 0, stage: :idle, installed: %{}]
  @foreman 7100
  @works 7101
  @crew 7102
  @traffic 7103
  @address %{
    request: {@foreman, @works},
    offer: {@works, @crew},
    ack: {@crew, @works},
    asking: {@crew, @traffic},
    grant: {@traffic, @crew},
    readback: {@crew, @traffic}
  }
  @labels %{
    request: "Requesting a receiving truss",
    offer: "Offering the load to the crew",
    ack: "Confirming the crew",
    pickup: "Lowering the truss and engaging the carrier",
    loaded: "Lifting clear of the bed",
    asking: "Holding for 7A",
    grant: "Issuing clearance",
    readback: "Reading back clearance",
    crossing: "Transiting 7A",
    outbound: "Hauling to Ring Eight",
    installed: "Installed"
  }
  defp channel, do: Frequency.khz(407_125)
  defp rx(id), do: Receiver.tune(id, [channel()])
  defp station(@foreman), do: "Foreman"
  defp station(@works), do: "Bed 18"
  defp station(@crew), do: "Truss crew"
  defp station(@traffic), do: "7A control"

  defp say(d, from, to, kind, words, now) do
    air = Radio.call(d.air, rx(from), to, channel(), d.seq, kind, words, now)
    %{d | air: air, stage: kind}
  end

  defp request(d, i, t) do
    d = %{d | seq: d.seq + 1, load: %Truss{serial: d.seq + 1, pitch: i}}
    say(d, @foreman, @works, :request, "Bed eighteen, receiving truss for pitch #{i + 24}.", t)
  end

  defp listen(d, t) do
    case Radio.take_due(d.air, t) do
      {at, [tx], air} when tx.ref == d.seq and tx.kind == d.stage ->
        {sender, receiver} = @address[d.stage]

        if tx.from == sender and Radio.receive_at(rx(receiver), tx, at) == :addressed do
          delivered(d, tx, air, at, t)
        else
          d
        end

      _ ->
        d
    end
  end

  defp delivered(d, tx, air, at, t) do
    next = %{d | air: air}

    case tx.kind do
      :request ->
        say(
          next,
          @works,
          @crew,
          :offer,
          "Truss #{d.seq} seated. Eight shoes to bed eighteen.",
          at
        )

      :offer ->
        say(
          next,
          @crew,
          @works,
          :ack,
          "Bed eighteen, eight shoes accepting truss #{d.seq}.",
          at
        )

      :ack ->
        %{next | stage: :pickup}

      :asking ->
        say(
          %{next | crossing: d.seq},
          @traffic,
          @crew,
          :grant,
          "Truss #{d.seq}, seven alpha reserved. Cleared outbound.",
          at
        )

      :grant ->
        say(next, @crew, @traffic, :readback, "Crossing seven alpha with truss #{d.seq}.", at)

      :readback ->
        %{next | stage: :crossing}
    end
    |> listen(t)
  end

  defp permit(:pickup), do: 1
  defp permit(stage) when stage in [:loaded, :asking, :grant, :readback], do: 2
  defp permit(:crossing), do: 3
  defp permit(stage) when stage in [:outbound, :installed], do: 4
  defp permit(_), do: 0

  def order(%{works: %{load: %Truss{} = l, stage: stage}}),
    do: ";W,#{l.serial},#{l.pitch},#{permit(stage)}"

  def order(_), do: ""

  defp proof("F2|" <> rows) do
    case Enum.filter(String.split(rows, ";"), &String.starts_with?(&1, "W,")) do
      ["W," <> s] ->
        case Enum.map(String.split(s, ","), &Integer.parse/1) do
          [{a, ""}, {b, ""}, {n, ""}, {m, ""}] when a >= 0 and n >= 0 and m in 0..3 ->
            {a, b, n, m}

          _ ->
            nil
        end

      _ ->
        nil
    end
  end

  defp proof(_), do: nil

  # Empty heartbeat means the pilot can take the new order. A pre-upgrade
  # flight with a checkpoint finishes along its original route first.
  def observe(line, progress, rows, t) do
    case {line[:works], proof(progress)} do
      {nil, {0, 0, 0, 0}} ->
        d = %__MODULE__{air: Radio.survey(%Radio{}, Map.new(@foreman..@traffic, &{&1, nil}))}
        runs = if rows[1], do: line.runs, else: Map.delete(line.runs, 1)
        {Map.put(%{line | runs: runs}, :works, d), rows}

      {%{load: %Truss{serial: s, pitch: i}} = d, {s, i, n, m}} ->
        sample = rows[1]

        d =
          case {d.stage, m, sample} do
            {:pickup, 1, {^i, -1, 0, 0, 0, burn}} when n > 0 and burn > 0 ->
              %{d | stage: :loaded}

            {:loaded, 2, {^i, -1, 0, 0, 0, burn}} when n > 0 and burn > 0 ->
              say(
                d,
                @crew,
                @traffic,
                :asking,
                "Seven alpha, truss #{s} holding loaded. Request crossing.",
                t
              )

            {:crossing, 3, {^i, -1, phase, distance, _, burn}}
            when d.crossing == s and n > 0 and burn > 0 and
                   ((phase == 4 and distance >= 125_000_000) or phase in 5..9) ->
              %{d | stage: :outbound, crossing: nil}

            _ ->
              listen(d, t)
          end

        valid = m == 3 and d.stage in [:outbound, :installed]
        {%{line | works: d}, if(valid, do: rows, else: Map.delete(rows, 1))}

      {%{load: %Truss{}}, _} ->
        {line, Map.delete(rows, 1)}

      _ ->
        {line, rows}
    end
  end

  def reconcile(%{works: d} = line, t, ready) do
    cond do
      d.stage == :installed and is_nil(line.runs[1]) ->
        reconcile(%{line | works: %{d | load: nil, stage: :idle}}, t, ready)

      d.stage == :outbound and Map.has_key?(line.receipts, {d.load.pitch, -1}) ->
        l = %{d.load | installed_at: line.receipts[{d.load.pitch, -1}]}

        %{
          line
          | works: %{
              d
              | load: l,
                stage: :installed,
                installed: Map.put_new(d.installed, l.serial, l)
            }
        }

      d.stage == :idle and is_nil(line.runs[1]) and is_nil(line[:visit]) ->
        i =
          Enum.find(
            line.first..(line.first + 24),
            &(line.steps[&1] == -1 and Map.get(line.steps, &1 - 1, 46) != -1)
          )

        if i && i <= 2000 && ready.(i) do
          %{line | works: request(d, i, t), runs: Map.put(line.runs, 1, {i, -1})}
        else
          line
        end

      true ->
        line
    end
  end

  def reconcile(line, _, _), do: line

  def view(%{works: %{load: %Truss{} = l} = d}, now) do
    calls =
      for tx <- Enum.take(d.air.pending ++ d.air.history, 3),
          do: {station(tx.from), Radio.words(tx, now)}

    %{
      serial: l.serial,
      pitch: l.pitch + 24,
      label: @labels[d.stage],
      stage: d.stage,
      crossing: d.crossing,
      calls: calls
    }
  end

  def view(_, _), do: nil
end
