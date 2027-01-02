defmodule Loom.Pace do
  @moduledoc """
  How long each leg of the mail run takes, counted only while Unreal flies the Skiff.
  A leg starts at a post or on leaving a hangar. The two starts are kept apart, because
  a hangar is much farther from the posts. This is an observation. No rule may read it.
  """
  alias Loom.{Post, Skiff}
  @kept 12
  @enough 3
  # A late sample can hide a pause. Never count more flight than this from one sample.
  @gap 3

  defstruct legs: %{}, flown: %{}

  @type start :: :post | :hangar | :unseen
  @type leg :: %{job: term(), start: start(), seconds: non_neg_integer(), at: integer()}
  @type t :: %__MODULE__{legs: %{pos_integer() => leg()}, flown: %{term() => [pos_integer()]}}

  @doc "Add one sample. `flying` holds the Skiffs under physics authority."
  @spec observe(t(), [Skiff.t()], MapSet.t(pos_integer()), integer()) :: t()
  def observe(%__MODULE__{} = book, skiffs, flying, now) do
    Enum.reduce(skiffs, book, fn s, book ->
      step(book, s.id, job(s), book.legs[s.id], s.id in flying, now)
    end)
  end

  @doc "A leg at least a minute longer than every recent one like it, or nil."
  @spec slow(t(), pos_integer()) ::
          %{stop: String.t(), seconds: pos_integer(), usual: {pos_integer(), pos_integer()}} | nil
  def slow(%__MODULE__{} = book, id) do
    with %{job: {_, stop}, start: start, seconds: seconds} <- book.legs[id],
         flown when length(flown) >= @enough <- Map.get(book.flown, {stop, start}, []),
         {least, most} = Enum.min_max(flown),
         true <- seconds >= most + 60 do
      %{stop: stop, seconds: seconds, usual: {least, most}}
    else
      _ -> nil
    end
  end

  defp job(%{activity: %{phase: :on_route}} = s), do: {Post.serial(s), Post.stop(s)}
  defp job(_), do: nil

  defp step(book, id, job, nil, _, now), do: begin(book, id, job, :unseen, now)

  defp step(book, id, job, %{job: job} = leg, flying, now) do
    flown = if flying and job, do: min(max(now - leg.at, 0), @gap), else: 0
    put_in(book.legs[id], %{leg | seconds: leg.seconds + flown, at: now})
  end

  defp step(book, id, job, %{job: nil}, _, now), do: begin(book, id, job, :hangar, now)
  # A call for fuel interrupts the leg. Its time says nothing about the next one.
  defp step(book, id, nil, _, _, now), do: begin(book, id, nil, :unseen, now)

  defp step(book, id, job, leg, _, now),
    do: book |> finish(leg) |> begin(id, job, :post, now)

  defp begin(book, id, job, start, now),
    do: put_in(book.legs[id], %{job: job, start: start, seconds: 0, at: now})

  defp finish(book, %{start: :unseen}), do: book

  defp finish(book, %{job: {_, stop}, start: start, seconds: seconds}) do
    update_in(book.flown, fn flown ->
      Map.update(flown, {stop, start}, [seconds], &Enum.take([seconds | &1], @kept))
    end)
  end

  @doc "Open the book beside the flight trails. Restarting Loom clears both."
  @spec start() :: atom()
  def start, do: :ets.new(__MODULE__, [:named_table, :protected, read_concurrency: true])

  @doc "Add one sample from the live flight. Only the process that opened the book may write."
  @spec sample(Loom.Universe.t(), map(), integer()) :: true
  def sample(world, %{owners: owners}, now) do
    flying =
      for s <- world.skiffs,
          owners[Loom.Flight.id(s.id)] == :physics,
          into: MapSet.new(),
          do: s.id

    :ets.insert(__MODULE__, {:book, observe(read(), world.skiffs, flying, now)})
  end

  @spec read() :: t()
  def read do
    case :ets.lookup(__MODULE__, :book) do
      [{:book, book}] -> book
      [] -> %__MODULE__{}
    end
  rescue
    ArgumentError -> %__MODULE__{}
  end
end
