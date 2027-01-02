defmodule Loom.Pump do
  @moduledoc "The rated flow is a mass per second. Every connected craft shares the same transfer limits."
  alias Loom.Mass
  @enforce_keys [:per_second]
  defstruct [:per_second]
  @opaque t :: %__MODULE__{per_second: Mass.t()}

  @spec rate(t()) :: Mass.t()
  def rate(t), do: t.per_second
  @spec standard() :: t()
  def standard, do: new(Mass.kg(2))

  @spec new(Mass.t()) :: t()
  def new(rate) do
    if Mass.to_grams(rate) == 0, do: raise(ArgumentError, "pump rate must be positive")
    %__MODULE__{per_second: rate}
  end

  @doc "At most the rated flow, outstanding order and available stock."
  @spec amount(t(), non_neg_integer(), Mass.t(), Mass.t()) :: Mass.t()
  def amount(%__MODULE__{per_second: flow}, seconds, order, stock)
      when is_integer(seconds) and seconds >= 0 do
    Mass.grams(Mass.to_grams(flow) * seconds) |> Mass.lesser(order) |> Mass.lesser(stock)
  end

  @spec seconds(t(), Mass.t()) :: non_neg_integer()
  def seconds(%__MODULE__{per_second: flow}, amount) do
    rate = Mass.to_grams(flow)
    div(Mass.to_grams(amount) + rate - 1, rate)
  end
end
