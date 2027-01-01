defmodule Loom.MagnetWorks do
  @moduledoc """
  One dispatch cell at OT_pack. The foreman releases a magnet to the flight
  lane only after a readback on Old Town's shared radio. The serial is tied
  to the absolute pitch, never the scrolling display column. A top-entry
  carrier holds the winding until the matching pin crew confirms closure.
  Earlier side-entry flights retain their original handoff.
  """
  alias Loom.Radio
  alias Loom.Radio.{Frequency, Receiver}
  @foreman 7100
  @works 7201
  @crew 7202
  @lane 3
  @calls [:magnet_request, :magnet_offer, :magnet_ack]
  defmodule Pack do
    @enforce_keys [:pitch, :serial, :stage, :source]
    defstruct [:pitch, :serial, :stage, :source, :assigned_at, :seated_at, :secured_at, :home_at]

    @type t :: %__MODULE__{
            pitch: -23..2000,
            serial: pos_integer(),
            stage:
              :magnet_request
              | :magnet_offer
              | :magnet_ack
              | :flight
              | :holding
              | :returning
              | :home,
            source: :survey | :receipt | :inherited,
            assigned_at: integer() | nil,
            seated_at: integer() | nil,
            secured_at: integer() | nil,
            home_at: integer() | nil
          }
  end

  defstruct [:active, packs: %{}, awaiting: []]

  @type t :: %__MODULE__{
          active: integer() | nil,
          packs: %{optional(integer()) => Pack.t()},
          awaiting: [integer()]
        }
  def stations, do: %{@works => "Magnet works", @crew => "Magnet crew"}
  defp channel, do: Frequency.khz(407_125)
  defp rx(id), do: Receiver.tune(id, [channel()])

  defp exchange(p, :magnet_request),
    do: {@foreman, @works, "Magnet works, saddle ready at pitch #{p.serial}. Request winding."}

  defp exchange(p, :magnet_offer),
    do: {@works, @crew, "Magnet #{p.serial} assigned to pitch #{p.serial}. Confirm pickup."}

  defp exchange(p, :magnet_ack),
    do: {@crew, @works, "Taking magnet #{p.serial} to pitch #{p.serial}."}

  defp store(m, p), do: %{m | packs: Map.put(m.packs, p.pitch, p)}

  defp say(d, m, p, stage, t) do
    {from, to, words} = exchange(p, stage)
    air = Radio.call(d.air, rx(from), to, channel(), p.serial, stage, words, t)
    {%{d | air: air}, store(m, %{p | stage: stage})}
  end

  def deliver(%{kind: kind} = tx, {d, %__MODULE__{} = m} = pair) when kind in @calls do
    with %Pack{stage: ^kind} = p <- m.packs[m.active],
         true <- tx.ref == p.serial,
         {from, to, _} <- exchange(p, kind),
         true <- tx.from == from,
         :addressed <- Radio.receive_at(rx(to), tx, tx.finish) do
      case kind do
        :magnet_request -> say(d, m, p, :magnet_offer, tx.finish)
        :magnet_offer -> say(d, m, p, :magnet_ack, tx.finish)
        :magnet_ack -> {d, store(m, %{p | stage: :flight, assigned_at: tx.finish})}
      end
    else
      _ -> pair
    end
  end

  def deliver(_, pair), do: pair

  defp dispatch(%{active: nil} = m, line, t) do
    case line.runs[@lane] do
      {i, 5} ->
        # A pre-upgrade pilot keeps its existing clearance and trajectory.
        p = %Pack{pitch: i, serial: i + 24, stage: :flight, source: :inherited}
        {store(%{m | active: i}, p), line}

      nil ->
        i =
          Enum.find(line.first..(line.first + 24), fn i ->
            line.steps[i] == 5 and not Map.has_key?(m.packs, i)
          end)

        if i do
          source = if Map.has_key?(line.receipts, {i, 4}), do: :receipt, else: :survey
          p = %Pack{pitch: i, serial: i + 24, stage: :magnet_request, source: source}
          {d, m} = say(line.traffic, %{m | active: i}, p, :magnet_request, t)
          {m, %{line | traffic: d}}
        else
          {m, line}
        end
    end
  end

  defp dispatch(m, line, _), do: {m, line}

  defp advance(m, line, t) do
    i = m.active

    case m.packs[i] do
      %Pack{stage: :flight} = p ->
        case line.receipts[{i, 5}] do
          nil ->
            runs = Map.put_new(line.runs, @lane, {i, 5})
            {m, %{line | runs: runs}}

          at ->
            stage = if line[:top_entry] == i, do: :holding, else: :returning

            active =
              store(%{m | awaiting: [i | m.awaiting]}, %{p | seated_at: at, stage: stage})

            advance(active, line, t)
        end

      %Pack{stage: :returning} = p when not is_map_key(line.runs, @lane) ->
        {store(%{m | active: nil}, %{p | stage: :home, home_at: t}), line}

      _ ->
        {m, line}
    end
  end

  defp pins(m, line) do
    Enum.reduce(m.awaiting, m, fn i, acc ->
      case line.receipts[{i, 6}] do
        nil ->
          acc

        at ->
          pack = acc.packs[i]
          stage = if pack.stage == :holding, do: :returning, else: pack.stage

          store(%{acc | awaiting: List.delete(acc.awaiting, i)}, %{
            pack
            | secured_at: at,
              stage: stage
          })
      end
    end)
  end

  def reconcile(%{traffic: _} = line, t) do
    m = Map.get(line, :magnets, %__MODULE__{})
    {m, line} = dispatch(m, line, t)
    {m, line} = advance(m, line, t)
    Map.put(line, :magnets, pins(m, line))
  end

  def reconcile(line, _), do: line

  # Only a confirmed, matching pilot may register the new approach.
  # Persist that choice across restarts and subsequent packets without D,8.
  def approach(%{runs: %{3 => {i, 5}}} = line, %{3 => {i, 5, _, _, _, _}}, text) do
    if "D,8" in String.split(text, ";"), do: Map.put(line, :top_entry, i), else: line
  end

  def approach(line, _, _), do: line

  defp holding?(line, i) do
    line[:top_entry] == i and not Map.has_key?(line.receipts, {i, 6})
  end

  def home_reports(%{runs: %{3 => {i, 5}}, magnets: %{active: i, packs: packs}} = line, text) do
    if not holding?(line, i) and Map.has_key?(line.receipts, {i, 5}) and
         Enum.any?(String.split(text, ";"), &String.starts_with?(&1, "+3,#{i},5,14,0,0,")) do
      [{i, {:magnet, map_size(packs)}}]
    else
      []
    end
  end

  def home_reports(_, _), do: []

  # Require settlement for new pilots. An inherited route without
  # per-engine readings keeps its previous commissioning contract.
  def gate(line, rows, text, visit) do
    case {line.runs[3], rows[3]} do
      {{i, 5}, {i, 5, 14, 0, 0, _}} ->
        settled =
          case visit do
            {:accounted, done, _} -> {:magnet, i} in done
            _ -> false
          end

        if holding?(line, i) ||
             (line[:magnet_meters] && !settled && !("N,#{i},legacy" in String.split(text, ";"))),
           do: Map.delete(rows, 3),
           else: rows

      _ ->
        rows
    end
  end

  def label(:magnet_request), do: "Foreman requesting a winding"
  def label(:magnet_offer), do: "Magnet works calling the carrier"
  def label(:magnet_ack), do: "Waiting for the crew’s readback"
  def label(:flight), do: "Pickup authorized"
  def label(:holding), do: "Holding the winding until the pins lock"
  def label(:returning), do: "Carrier returning"
  def label(:home), do: "Carrier home"

  def view(%{magnets: m} = line) do
    waiting =
      for i <- line.first..(line.first + 24), line.steps[i] == 5 and i != m.active, do: i + 24

    %{
      current: m.packs[m.active],
      packs: m.packs,
      waiting: waiting,
      awaiting: Enum.map(m.awaiting, &(&1 + 24))
    }
  end

  def view(_), do: nil
end
