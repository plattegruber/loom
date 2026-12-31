defmodule Loom.Mass do
  @moduledoc """
  A nonnegative mass with one representation. Kilogram inputs are rounded
  once to the nearest gram at the boundary. Use explicit conversions at I/O.
  """
  @enforce_keys [:grams]
  defstruct [:grams]
  @opaque t :: %__MODULE__{grams: non_neg_integer()}

  @doc "Construct an exact mass from an integer gram count."
  @spec grams(non_neg_integer()) :: t()
  def grams(g) when is_integer(g) and g >= 0, do: %__MODULE__{grams: g}
  def grams(_), do: raise(ArgumentError, "expected whole nonnegative grams")

  @doc "Construct a mass from kilograms, checking sign before rounding."
  @spec kg(number()) :: t()
  def kg(n) when is_number(n) and n >= 0, do: grams(round(n * 1000))
  def kg(_), do: raise(ArgumentError, "expected nonnegative kilograms")

  @spec to_grams(t()) :: non_neg_integer()
  def to_grams(%__MODULE__{grams: g}) when is_integer(g) and g >= 0, do: g

  @spec to_kg(t()) :: number()
  def to_kg(mass) do
    g = to_grams(mass)
    if rem(g, 1000) == 0, do: div(g, 1000), else: g / 1000
  end

  @spec add(t(), t()) :: t()
  def add(a, b), do: grams(to_grams(a) + to_grams(b))

  @doc "Reject an overdraft. Emergency mobility is a separate pilot rule."
  @spec subtract(t(), t()) :: t()
  def subtract(a, b), do: grams(to_grams(a) - to_grams(b))

  @spec at_most?(t(), t()) :: boolean()
  def at_most?(mass, limit), do: to_grams(mass) <= to_grams(limit)

  @spec lesser(t(), t()) :: t()
  def lesser(a, b), do: grams(min(to_grams(a), to_grams(b)))
end
