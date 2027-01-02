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

  # RingFreight.ServiceRow stores the resume token losslessly. There are
  # 19 values on direct flights and three more on mobile service.
  @relief [2, 3, 1, 4, 5, 5, 5, 4, 4, 2, 3, 3, 1, 1, 7, 6, 6, 6, 5, 1, 8, 3]
  defp row(<<"G", fields::binary>>) when byte_size(fields) in [73, 85] do
    widths = if byte_size(fields) == 73, do: Enum.take(@relief, 19), else: @relief

    [i, id, l, g, x, y, z, v, tip, door, free, arm, version, stage, d, s, a, w, burn | extra] =
      unpack(fields, widths)

    half = 34_359_738_368
    pos = 536_870_912
    pilot = Enum.join([version, stage, d, s - half, a - half, w - half, burn], "/")

    Enum.join(
      [
        "R",
        i - 24,
        id,
        l,
        g,
        x - pos,
        y - pos,
        z - pos,
        v,
        tip,
        door,
        "#{free}:#{arm}:#{pilot}" | extra
      ],
      ","
    )
  end

  defp row(<<"H", fields::binary-size(20)>>) do
    [id, cycle, l, d, v, burn, contact] = unpack(fields, [1, 4, 1, 5, 3, 5, 1])
    Enum.join(["J", id, cycle, l, d, v - 131_072, burn, contact], ",")
  end

  defp row(<<"I", fields::binary-size(30)>>) do
    [id, cycle, l, d, v, burn, contact, arm, gap, door, seconds] =
      unpack(fields, [1, 4, 1, 5, 3, 5, 1, 3, 3, 1, 3])

    Enum.join(["J", id, cycle, l, d, v - 131_072, burn, contact, arm, gap, door, seconds], ",")
  end

  defp row(<<tag, _::binary>>) when tag in [?C, ?X, ?Y, ?G, ?H, ?I], do: raise(ArgumentError)
  defp row(other), do: other

  defp unpack(<<>>, []), do: []

  defp unpack(bytes, [width | rest]) do
    <<field::binary-size(width), tail::binary>> = bytes
    [n(field) | unpack(tail, rest)]
  end
end
