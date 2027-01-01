defmodule Loom.Radio do
  @moduledoc """
  Reliable local voice traffic on the quay. A transmitter speaks one sentence at a time.
  Separate transmitters may speak concurrently. Radio 0 is Argosy control.
  """
  defmodule Frequency do
    @moduledoc "Exact carrier frequency, in integer kHz."
    @enforce_keys [:khz]
    defstruct [:khz]
    @opaque t :: %__MODULE__{khz: 30_000..2_999_999}
    @spec khz(pos_integer()) :: t()
    def khz(n) when is_integer(n) and n in 30_000..2_999_999, do: %__MODULE__{khz: n}
    @spec band(t()) :: :vhf | :uhf
    def band(%__MODULE__{khz: n}), do: if(n < 300_000, do: :vhf, else: :uhf)
    @spec label(t()) :: String.t()
    def label(%__MODULE__{khz: n} = f) do
      mhz = "#{div(n, 1000)}.#{String.pad_leading(to_string(rem(n, 1000)), 3, "0")}"
      "#{String.upcase(to_string(band(f)))} #{mhz} MHz"
    end
  end

  defmodule Receiver do
    @moduledoc "A station may monitor several carriers. Addressing is independent of tuning."
    @enforce_keys [:station, :channels]
    defstruct [:station, :channels]
    @type t :: %__MODULE__{station: non_neg_integer(), channels: [Loom.Radio.Frequency.t()]}
    @spec tune(non_neg_integer(), [Loom.Radio.Frequency.t()]) :: t()
    def tune(station, channels) when is_integer(station) and station >= 0 and is_list(channels) do
      Enum.each(channels, &Loom.Radio.Frequency.band/1)
      %__MODULE__{station: station, channels: Enum.uniq(channels)}
    end
  end

  defmodule Transmission do
    @moduledoc "An utterance with a stable sequence number and the stations within range."
    @enforce_keys [:seq, :kind, :ship, :lane, :start, :finish, :listeners]
    @derive Jason.Encoder
    defstruct @enforce_keys
    @type kind :: :request | :stand_by | :clearance | :readback
    @type t :: %__MODULE__{
            seq: pos_integer(),
            kind: kind(),
            ship: pos_integer(),
            lane: 1..6 | nil,
            start: integer(),
            finish: integer(),
            listeners: [non_neg_integer()]
          }
  end

  @range_m 10_000
  @history 60
  @derive Jason.Encoder
  defstruct seq: 0, pending: [], history: [], open: [], links: %{}

  @type t :: %__MODULE__{
          seq: non_neg_integer(),
          pending: [Transmission.t()],
          history: [Transmission.t()],
          open: [pos_integer()],
          links: %{optional(non_neg_integer()) => [non_neg_integer()]}
        }
  @spec calls() :: Frequency.t()
  def calls, do: Frequency.khz(126_500)
  @spec tower() :: Frequency.t()
  def tower, do: Frequency.khz(402_250)
  @doc "One speaker at 150 words per minute, with a minimum two-second key."
  @spec duration(String.t()) :: pos_integer()
  def duration(sentence), do: max(2, ceil(length(String.split(sentence)) / 2.5))
  @spec frequency(Transmission.t()) :: Frequency.t()
  def frequency(tx), do: if(sender(tx) == 0, do: tower(), else: calls())

  @typep address :: Transmission.t() | %{kind: Transmission.kind(), ship: pos_integer()}
  @spec sender(address()) :: non_neg_integer()
  def sender(%{kind: kind}) when kind in [:clearance, :stand_by], do: 0
  def sender(tx), do: tx.ship
  @spec recipient(address()) :: non_neg_integer()
  def recipient(tx), do: if(sender(tx) == 0, do: tx.ship, else: 0)

  @spec name(non_neg_integer()) :: String.t()
  def name(0), do: "Argosy"
  def name(id) when id in 8101..8288 and rem(id, 10) in 1..8, do: "DT-01 " <> to_string(id)
  def name(id), do: "Skiff " <> pad(id)
  defp pad(id), do: String.pad_leading(to_string(id), 2, "0")

  @spec text(
          Transmission.t()
          | %{kind: Transmission.kind(), ship: pos_integer(), lane: nil | 1..6}
        ) :: String.t()
  def text(%{kind: :request, ship: id}), do: "Argosy, #{name(id)} requesting propellant service."
  def text(%{kind: :stand_by, ship: id}), do: "#{name(id)}, stand by. Your place is held."

  def text(%{kind: :clearance, ship: id, lane: h}),
    do: "#{name(id)}, cleared to approach hangar #{pad(h)}. Confirm."

  def text(%{kind: :readback, ship: id, lane: h}), do: "Hangar #{pad(h)} confirmed, #{name(id)}."

  @spec words(Transmission.t(), integer()) :: String.t()
  def words(tx, now) do
    words = String.split(text(tx))
    count = div(length(words) * max(0, now - tx.start), tx.finish - tx.start)
    if now >= tx.finish, do: text(tx), else: Enum.join(Enum.take(words, count), " ") <> "…"
  end

  @doc "The listener may overhear an instruction without being its recipient."
  @spec receive_at(Receiver.t(), Transmission.t(), integer()) ::
          :silent | :speaking | :addressed | :overheard
  def receive_at(rx, tx, now) do
    cond do
      now < tx.start or rx.station not in tx.listeners or frequency(tx) not in rx.channels ->
        :silent

      now < tx.finish ->
        :speaking

      recipient(tx) == rx.station ->
        :addressed

      true ->
        :overheard
    end
  end

  @doc "Positions in the common quay frame. Persist only changes to connectivity, never the flight path."
  @spec survey(t(), map()) :: t()
  def survey(air, positions) do
    links =
      Map.new(positions, fn {id, [x, y, z]} ->
        peers =
          for {peer, [a, b, c]} <- positions,
              peer != id,
              (a - x) * (a - x) + (b - y) * (b - y) + (c - z) * (c - z) <= @range_m * @range_m,
              do: peer

        {id, Enum.sort(peers)}
      end)

    %{air | links: links}
  end

  @spec reachable?(t(), pos_integer()) :: boolean()
  def reachable?(air, id), do: map_size(air.links) == 0 or id in Map.get(air.links, 0, [])

  @doc "Each sender owns a single FIFO voice. Delivery happens only after the last word."
  @spec speak(t(), Transmission.kind(), pos_integer(), 1..6 | nil, integer(), [pos_integer()]) ::
          t()
  def speak(air, kind, id, lane, now, roster)
      when is_integer(now) and is_integer(id) and id > 0 do
    true = valid?(kind, lane)
    from = sender(%{kind: kind, ship: id})

    start =
      Enum.reduce(air.pending, now, fn tx, t ->
        if sender(tx) == from, do: max(t, tx.finish), else: t
      end)

    audience = Map.get(air.links, from, [0 | roster] -- [from])
    # A confirmed exchange uses a reliable link. A queued sentence keeps its audience.
    target = recipient(%{kind: kind, ship: id})
    audience = if id in air.open, do: Enum.uniq([target | audience]), else: audience
    true = target in audience
    seconds = duration(text(%{kind: kind, ship: id, lane: lane}))

    tx = %Transmission{
      seq: air.seq + 1,
      kind: kind,
      ship: id,
      lane: lane,
      start: start,
      finish: start + seconds,
      listeners: audience
    }

    open = if kind == :request, do: Enum.uniq([id | air.open]), else: air.open
    %{air | seq: tx.seq, pending: air.pending ++ [tx], open: open}
  end

  defp valid?(kind, lane) when kind in [:clearance, :readback], do: lane in 1..6
  defp valid?(kind, lane), do: kind in [:request, :stand_by] and is_nil(lane)

  @spec commitment(t(), pos_integer()) :: :calling | {:held, 1..6} | nil
  def commitment(air, id) do
    Enum.find_value(air.pending, fn
      %{ship: ^id, kind: :request} -> :calling
      %{ship: ^id, lane: h} when is_integer(h) -> {:held, h}
      _ -> nil
    end)
  end

  @spec take_due(t(), integer()) :: :idle | {integer(), [Transmission.t()], t()}
  def take_due(air, now) do
    case Enum.min_by(air.pending, & &1.finish, fn -> nil end) do
      %{finish: at} when at <= now ->
        {done, rest} = Enum.split_with(air.pending, &(&1.finish == at))
        history = Enum.take(Enum.reverse(done) ++ air.history, @history)
        {at, done, %{air | pending: rest, history: history}}

      _ ->
        :idle
    end
  end

  @spec restore(map()) :: t()
  def restore(row) do
    air = %__MODULE__{
      seq: Map.get(row, "seq", 0),
      open: Map.get(row, "open", []),
      links: Map.new(Map.get(row, "links", %{}), fn {k, v} -> {String.to_integer(k), v} end),
      history: Enum.map(Map.get(row, "history", []), &decode/1),
      pending: Enum.map(Map.get(row, "pending", []), &decode/1)
    }

    ids = Enum.map(air.pending ++ air.history, & &1.seq)

    unless is_integer(air.seq) and air.seq >= 0 and is_list(air.open) and
             Enum.all?(air.open, &(is_integer(&1) and &1 > 0)) and
             Enum.all?(ids, &(&1 <= air.seq)) and Enum.uniq(ids) == ids and
             Enum.all?(air.pending, &(&1.ship in air.open and recipient(&1) in &1.listeners)) do
      raise ArgumentError, "invalid saved radio queue"
    end

    air
  end

  defp decode(row) do
    kind =
      Enum.find([:request, :clearance, :readback, :stand_by], &(to_string(&1) == row["kind"]))

    unless valid?(kind, row["lane"]) and is_integer(row["start"]) and is_integer(row["finish"]) and
             row["finish"] > row["start"] and
             is_integer(row["ship"]) and row["ship"] > 0 and is_list(row["listeners"]) and
             is_integer(row["seq"]) and row["seq"] > 0,
           do: raise(ArgumentError, "invalid saved transmission")

    %Transmission{
      seq: row["seq"],
      kind: kind,
      ship: row["ship"],
      lane: row["lane"],
      start: row["start"],
      finish: row["finish"],
      listeners: row["listeners"]
    }
  end
end
