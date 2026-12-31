defmodule Loom.Ring do
  @moduledoc """
  One Ring Eight extension. The foreman knows the open socket. A crew
  can hear the call without knowing who else has offered. The installation
  record changes only after the physical adapter has committed the join.
  """
  alias Loom.{FuelTank, Mass, Radio, Vehicle}

  @part "B1-0002"
  @slot 1
  @crew 1
  @channel 407_125

  defmodule Crew do
    @enforce_keys [:id, :radio, :members, :load]
    defstruct @enforce_keys ++ [commitment: nil]

    @type t :: %__MODULE__{
            id: pos_integer(),
            radio: Radio.Receiver.t(),
            load: String.t() | nil,
            members: %{String.t() => Vehicle.t()},
            commitment: nil | String.t()
          }
  end

  defmodule Call do
    @enforce_keys [:kind, :from, :to, :part, :slot, :start, :finish, :listeners, :channel, :words]
    defstruct @enforce_keys

    @type t :: %__MODULE__{
            kind: :request | :offer | :decline | :grant | :readback,
            from: non_neg_integer(),
            to: non_neg_integer() | :all,
            part: String.t(),
            slot: non_neg_integer(),
            start: integer(),
            finish: integer(),
            listeners: [non_neg_integer()],
            channel: Radio.Frequency.t(),
            words: String.t()
          }
  end

  @enforce_keys [:crew, :links]
  defstruct @enforce_keys ++ [award: nil, installed: %{0 => "B1-0001"}, pending: nil, log: []]

  @type t :: %__MODULE__{
          crew: Crew.t(),
          links: map(),
          award: nil | pos_integer(),
          installed: %{non_neg_integer() => String.t()},
          pending: nil | Call.t(),
          log: [Call.t()]
        }

  def part, do: @part

  def clear(%{installed: %{@slot => @part}} = s) do
    if s.crew.commitment == grant(s.crew.id) do
      %{s | crew: %{s.crew | commitment: nil, load: nil}}
    else
      s
    end
  end

  def clear(s), do: s
  def channel, do: Radio.Frequency.khz(@channel)
  def grant(id), do: "r8/#{@slot}/#{@part}/#{id}"
  def pickup(id), do: "pickup/" <> grant(id)

  @spec for_pickup() :: t()
  def for_pickup, do: put_in(new().crew.load, nil)

  @spec secured(t(), String.t()) :: t()
  def secured(%{crew: %{id: id, load: nil}} = s, receipt) do
    if instruction(s) == pickup(id) and receipt == grant(id),
      do: put_in(s.crew.load, @part),
      else: s
  end

  def secured(s, _), do: s

  @spec new() :: t()
  def new do
    members =
      Map.new(1..8, fn i ->
        {"r8-dt-#{i}", Vehicle.new(Mass.kg(4390), FuelTank.new(Mass.kg(110), Mass.kg(110)))}
      end)

    crew = %Crew{
      id: @crew,
      radio: Radio.Receiver.tune(@crew, [channel()]),
      members: members,
      load: @part
    }

    survey = Radio.survey(%Radio{}, %{0 => [0, 0, 0], @crew => [66, -84, 8]})
    %__MODULE__{crew: crew, links: survey.links}
  end

  @doc "A crew decision takes only owned state and a received utterance."
  @spec hear(Crew.t(), Call.t(), integer()) ::
          :silent | :overheard | :offer | :decline | :readback
  def hear(crew, call, at) do
    cond do
      at < call.finish or crew.id not in call.listeners or call.channel not in crew.radio.channels ->
        :silent

      call.to not in [:all, crew.id] ->
        :overheard

      call.from != 0 or call.slot != @slot or call.part != @part or crew.load not in [nil, @part] ->
        :silent

      call.kind == :request ->
        if available?(crew), do: :offer, else: :decline

      call.kind == :grant and call.to == crew.id ->
        if available?(crew), do: :readback, else: :decline

      true ->
        :silent
    end
  end

  defp available?(crew) do
    is_nil(crew.commitment) and map_size(crew.members) == 8 and
      Enum.all?(crew.members, fn {_, v} -> !Mass.at_most?(Vehicle.fuel(v), Mass.kg(40)) end)
  end

  @spec award(t(), Call.t(), integer()) :: t()
  def award(
        %{award: nil, pending: nil} = s,
        %Call{kind: :offer, to: 0, slot: @slot, part: @part} = m,
        at
      )
      when at >= m.finish do
    if s.installed[0] && !s.installed[@slot] && m.from > 0 && 0 in m.listeners &&
         m.channel == channel() do
      say(
        %{s | award: m.from},
        :grant,
        0,
        m.from,
        at,
        "Crew #{m.from}, take #{@part} to socket one. Confirm."
      )
    else
      s
    end
  end

  def award(s, _, _), do: s

  @spec start(t(), integer()) :: t()
  def start(%{pending: nil, award: nil} = s, at) do
    if s.installed[0] && !s.installed[@slot] do
      say(s, :request, 0, :all, at, "Ring Eight requesting a receiving truss for socket one.")
    else
      s
    end
  end

  def start(s, _), do: s

  defp say(s, kind, from, to, at, words) do
    call = %Call{
      kind: kind,
      from: from,
      to: to,
      start: at,
      finish: at + Radio.duration(words),
      slot: @slot,
      part: @part,
      channel: channel(),
      listeners: Map.get(s.links, from, []),
      words: words
    }

    %{s | pending: call}
  end

  @spec advance(t(), integer()) :: t()
  def advance(%{pending: %Call{finish: at} = call} = s, now) when at <= now do
    next = %{s | pending: nil, log: Enum.take([call | s.log], 32)}
    advance(deliver(next, call, at), now)
  end

  def advance(s, _), do: s

  defp deliver(s, %{kind: :offer} = m, at), do: award(s, m, at)

  defp deliver(s, %{kind: kind, from: id, to: 0, part: @part, slot: @slot} = m, _)
       when kind in [:readback, :decline] do
    cond do
      0 not in m.listeners or m.channel != channel() or s.award != id or s.crew.id != id ->
        s

      kind == :decline ->
        %{s | award: nil}

      available?(s.crew) and s.crew.load in [nil, @part] ->
        put_in(s.crew.commitment, grant(id))

      true ->
        say(s, :decline, id, 0, m.finish, "Crew #{id} unable. Reopen socket one.")
    end
  end

  defp deliver(s, m, at) do
    id = s.crew.id

    case hear(s.crew, m, at) do
      :offer ->
        words =
          if s.crew.load,
            do: "Crew #{id}, eight attached, #{@part} ready for service.",
            else: "Crew #{id}, eight available. Request pickup at the freight rack."

        say(s, :offer, id, 0, at, words)

      :decline ->
        say(s, :decline, id, 0, at, "Crew #{id} unavailable. Keep the request open.")

      :readback ->
        say(s, :readback, id, 0, at, "Socket one, #{@part}, crew #{id} confirmed.")

      _ ->
        s
    end
  end

  def instruction(%{crew: %{id: id, commitment: tag}, award: id} = s) when is_binary(tag) do
    cond do
      tag != grant(id) or not is_nil(s.installed[@slot]) -> "waiting"
      s.crew.load == nil -> pickup(id)
      s.crew.load == @part -> tag
      true -> "waiting"
    end
  end

  def instruction(_), do: "waiting"

  def meter(s, readings) when length(readings) == 8 do
    members =
      Enum.with_index(readings, 1)
      |> Enum.reduce(s.crew.members, fn {amount, i}, acc ->
        Map.update!(acc, "r8-dt-#{i}", &Vehicle.meter(&1, amount))
      end)

    put_in(s.crew.members, members)
  end

  @doc "Project the durable installation receipt. The crew remains committed until clear."
  def accept(s, tag) do
    if instruction(s) == tag and tag == grant(s.crew.id) do
      %{s | installed: Map.put(s.installed, @slot, @part)}
    else
      s
    end
  end
end
