defmodule Loom.OldTown do
  @moduledoc """
  Ring Eight's dedicated manufacturing sites. One magnet is commissioned in this
  watch. Preserve every existing survey and receipt, including on upgrade.
  """
  alias Loom.RingLine

  @sites ~w(OT_carriage OT_chord OT_bridge OT_pack OT_saddle OT_lines OT_plant OT_bus OT_test OT_radiator OT_plate OT_hatch OT_camp OT_dock OT_district OT_cowl)
  @id "r8-pack-001"
  @tag "OT_pack/17/001"
  @bay -7
  @seat [-444.0876867770585, 42.0, 28.744608924075]
  @rotation [0.0, -0.00733031720946, 0.0, 0.99997313286388]
  @phases [
    "Opening the dispatch cell",
    "Approaching the magnet",
    "Engaging eight shoes",
    "Clearing the roof",
    "Crossing to Ring Eight",
    "Braking over the saddle",
    "Seating the magnet",
    "Releasing the shoes",
    "Clearing the receiver",
    "Closing both jaws",
    "Driving four pins",
    "Magnet secured"
  ]
  def sites, do: @sites
  @doc "One queue per factory. Only the next required article in each bay may be requested."
  def queues(line) do
    Enum.reduce(-23..1, Map.new(@sites, &{&1, []}), fn i, queues ->
      op = line.steps[i]

      case factory(op) do
        nil -> queues
        site -> Map.update!(queues, site, fn entries -> entries ++ [{i, op}] end)
      end
    end)
  end

  def id, do: @id
  def visit, do: @tag
  def dock, do: List.update_at(@seat, 1, &(&1 + 330.0))
  def rotation, do: @rotation
  def seat, do: @seat
  def factory(-1), do: "OT_chord"
  def factory(i) when i in [2, 3], do: "OT_bridge"
  def factory(i) when i in [4, 6], do: "OT_saddle"
  def factory(5), do: "OT_pack"

  def factory(i) when i in 7..15,
    do:
      Enum.at(
        ~w(OT_lines OT_bus OT_plant OT_radiator OT_test OT_plate OT_hatch OT_dock OT_district),
        i - 7
      )

  def factory(i) when i in 16..45, do: "OT_cowl"
  def factory(_), do: nil
  def survey(line), do: Enum.map_join(-23..1, ";", fn i -> "#{line.steps[i]},0" end)

  defp observed(raw) do
    case String.split(raw, "/") |> Enum.map(&Integer.parse/1) do
      [{phase, ""}, {ms, ""} | rest] when phase in 0..11 and ms >= 0 and length(rest) == 24 ->
        pads = Enum.chunk_every(rest, 3)

        valid =
          Enum.all?(pads, fn
            [{r, ""}, {v, ""}, {g, ""}]
            when r in -1500..12_040_000 and abs(v) <= 3_000_000 and g in 0..110_000 ->
              true

            _ ->
              false
          end)

        if valid, do: {phase, pads}, else: {-1, []}

      _ ->
        {-1, []}
    end
  end

  defp delta(a, b), do: Enum.sum(Enum.zip_with(a, b, fn x, y -> (x - y) * (x - y) end))

  defp at_rest?(m) do
    delta(m["p"], @seat) <= 0.0015 * 0.0015 and
      delta(m["v"], [0, 0, 0]) < 1.0e-6 and delta(m["w"], [0, 0, 0]) < 1.0e-8 and
      min(delta(m["q"], @rotation), delta(m["q"], Enum.map(@rotation, &(-&1)))) < 2.5e-9
  end

  def observe(line, status, clear) do
    entity = status.entities[@id]
    fields = entity["fields"]
    {phase, pads} = observed(fields["progress"])
    online = status.owners[@id] == :physics
    active = online and fields["order"] == @tag

    dispatch =
      online and fields["order"] == "waiting" and
        List.first(queues(line)["OT_pack"]) == {@bay, 5}

    free =
      length(pads) == 8 and
        Enum.all?(pads, fn [{r, _}, {v, _}, {g, _}] ->
          abs(r - 12_000_000) <= 1000 and abs(v) <= 1000 and g > 0
        end)

    line = if clear and line.steps[1] == -1, do: put_in(line.steps[1], 0), else: line

    line =
      if active and phase == 11 and free and line.steps[@bay] == 5 and at_rest?(entity["motion"]) do
        now = div(status.at, 1000)

        %{
          line
          | steps: Map.put(line.steps, @bay, 7),
            receipts: line.receipts |> Map.put({@bay, 5}, now) |> Map.put({@bay, 6}, now)
        }
      else
        line
      end

    rows =
      Enum.map(RingLine.schedule(line), fn r ->
        running = active and r.bay == @bay and r.op == 5 and phase in 0..10
        Map.merge(r, %{ms: 0, elapsed: 0, running: running, site: factory(r.op)})
      end)

    title =
      cond do
        phase == 11 and line.steps[@bay] == 5 -> "Verifying capture"
        phase < 0 and line.steps[@bay] > 5 -> "Previous installation"
        phase < 0 -> "Awaiting flight authority"
        true -> Enum.at(@phases, phase)
      end

    {line,
     %{
       rows: rows,
       receipts: line.receipts,
       online: online,
       queues: queues(line),
       dispatch: dispatch,
       magnet: title,
       phase: phase
     }}
  end
end
