defmodule Loom.TrussBeds do
  @moduledoc """
  Old Town factory survey. Lane and crew identities are permanent, even
  when some beds are unavailable. Datum is the seat in local metres.
  """
  @survey [
    {1, 18, {-3053.5, 1648, -702.66}},
    {22, 16, {-3124.5, 1550, -844.66}},
    {23, 14, {-3081.5, 1452, -758.66}},
    {24, 17, {-3272.5, 1648, -1140.66}},
    {25, 15, {-3223, 1550, -1041.66}},
    {26, 13, {-3305, 1452, -1205.66}}
  ]
  @lanes for {l, _, _} <- @survey, do: l
  def lanes, do: @lanes

  for {{lane, bed, datum}, team} <- Enum.with_index(@survey, 1) do
    def bed(unquote(lane)), do: unquote(bed)
    def team(unquote(bed)), do: unquote(team)
    def datum(unquote(bed)), do: unquote(Macro.escape(datum))
  end

  # Bed 14 must stop twice more on the loaded leg to clear its transfer rail.
  def allowance(14), do: Loom.Mass.kg(34)
  def allowance(_), do: Loom.Mass.kg(30)

  def ids(bed) do
    base = 8100 + 10 * team(bed)
    (base + 1)..(base + 8)
  end
end
