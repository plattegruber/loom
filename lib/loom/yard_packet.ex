defmodule Loom.YardPacket do
  @moduledoc """
  Compact Unreal freight checkpoint. One ActorSync value covers the 27 pilots,
  six truss cursors, 56 individual meters and a relief flight. Expand at
  the boundary so the same receipt and authority checks apply after a restart.
  """
  @digits "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz-_"
  @values @digits |> String.to_charlist() |> Enum.with_index() |> Map.new()

  @spec expand(binary() | nil) :: binary() | nil
  def expand("F2|D,6;" <> bytes) when byte_size(bytes) <= 1017 do
    "F2|D,6;" <> Enum.map_join(String.split(bytes, ";"), ";", &row/1)
  rescue
    KeyError -> nil
    ArgumentError -> nil
  end

  def expand("F2|D,6;" <> _), do: nil
  def expand(text), do: text

  defp n(bin) do
    for <<b <- bin>>, reduce: 0 do
      acc -> acc * 64 + Map.fetch!(@values, b)
    end
  end

  defp row(
         <<"C", l::binary-size(1), p::binary-size(2), k::binary-size(1), s::binary-size(1),
           x::binary-size(7), v::binary-size(5), g::binary-size(4)>>
       ) do
    "+" <> Enum.join([n(l), n(p) - 24, n(k) - 1, n(s), n(x), n(v) - 536_870_912, n(g)], ",")
  end

  defp row(
         <<"X", l::binary-size(1), p::binary-size(2), id::binary-size(2), t::binary-size(3),
           m::binary-size(1), fuel::binary-size(24)>>
       ) do
    meters = for <<g::binary-size(3) <- fuel>>, do: n(g)
    "T,#{n(l)},#{n(id)},#{n(p) - 24},#{n(t)},#{n(m)};M,#{n(p) - 24}," <> Enum.join(meters, ",")
  end

  # Keep OT_pack separate. A truss and a magnet can check in from the
  # same pitch before the truss crew has finished refuelling.
  defp row(<<"Y", p::binary-size(2), fuel::binary-size(24)>>) do
    meters = for <<g::binary-size(3) <- fuel>>, do: n(g)
    "N,#{n(p) - 24}," <> Enum.join(meters, ",")
  end

  defp row(<<tag, _::binary>>) when tag in [?C, ?X, ?Y], do: raise(ArgumentError)
  defp row(other), do: other
end
