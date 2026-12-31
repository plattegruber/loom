defmodule Loom.FuelTank do
  @moduledoc "Fuel capacity and contents, shared by the refinery and the fleet."
  alias Loom.Mass
  @enforce_keys [:capacity, :remaining]
  defstruct [:capacity, :remaining]
  @type t :: %__MODULE__{capacity: Mass.t(), remaining: Mass.t()}

  @doc "A tank has positive capacity. An impossible reading fails on import."
  @spec new(Mass.t(), Mass.t()) :: t()
  def new(capacity, remaining) do
    limit = Mass.to_grams(capacity)

    if limit == 0 or Mass.to_grams(remaining) > limit,
      do: raise(ArgumentError, "invalid tank capacity or contents")

    %__MODULE__{capacity: capacity, remaining: remaining}
  end

  @spec space(t()) :: Mass.t()
  def space(t), do: Mass.subtract(t.capacity, t.remaining)

  @spec credit(t(), Mass.t()) :: t()
  def credit(t, amount), do: new(t.capacity, Mass.add(t.remaining, amount))

  @spec debit(t(), Mass.t()) :: t()
  def debit(t, amount), do: new(t.capacity, Mass.subtract(t.remaining, amount))

  @spec fraction(t()) :: float()
  def fraction(t), do: Mass.to_grams(t.remaining) / Mass.to_grams(t.capacity)
end
