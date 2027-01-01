defmodule Loom.RingProductionTest do
  use ExUnit.Case, async: true
  alias Loom.{RingLine, RingProduction}

  defp start do
    base = RingLine.initial() |> put_in([:steps, -7], 7) |> put_in([:steps, 1], 0)
    {line, _} = RingProduction.observe(base, status("", "", :host))
    line
  end

  defp status(order, progress, owner) do
    id = RingLine.id()

    %{
      at: 42000,
      entities: %{id => %{"fields" => %{"order" => order, "progress" => progress}}},
      owners: %{id => owner}
    }
  end

  defp sample(line, phase, opts \\ []) do
    rows =
      Enum.map_join(line.runs, ";", fn {lane, {i, k}} ->
        "#{lane},#{i},#{k},#{phase},#{Keyword.get(opts, :gap, 0)},0,250"
      end)

    RingProduction.observe(
      line,
      status(
        Keyword.get(opts, :order, RingProduction.order(line)),
        "F2|" <> rows,
        Keyword.get(opts, :owner, :physics)
      )
    )
  end

  test "stale, early, out-of-tolerance and held samples cannot install or release freight" do
    a = start()
    assert map_size(a.runs) >= 10

    for {p, opts} <- [
          {9, [owner: :host]},
          {9, [gap: 1501]},
          {9, [order: "old"]},
          {6, []},
          {14, []}
        ] do
      assert {^a, _} = sample(a, p, opts)
    end

    {b, _} = sample(a, 9)
    assert map_size(b.receipts) == map_size(a.runs)
    assert {^b, _} = sample(b, 9, order: RingProduction.order(a))
    assert {^b, _} = sample(b, 14, owner: :host)
  end

  @tag :tmp_dir
  test "the last tray rolls the window, preserves history and commissions the next truss after reload",
       %{tmp_dir: dir} do
    a = start()

    line =
      Enum.reduce_while(1..200, a, fn _, l ->
        {b, _} = sample(l, 9)
        {c, _} = sample(b, 14)
        if c.first > -23, do: {:halt, c}, else: {:cont, c}
      end)

    assert line.first > -23
    assert line.receipts[{-23, 45}] == 42
    assert line.steps[2] == -1
    assert line.runs[1] == {2, -1}
    file = Path.join(dir, "line")
    Loom.Flight.save(file, line)
    assert Loom.Flight.load(file) == line
    assert byte_size(RingProduction.order(line)) < 1024
  end

  test "the other surviving arc is skipped and closure never commissions past the second gap" do
    assert RingProduction.physical(1001) == 1501
    a = %{start() | first: 1976, steps: Map.new(1976..2000, &{&1, 46}), runs: %{}}
    assert {^a, _} = sample(a, 9)
  end
end
