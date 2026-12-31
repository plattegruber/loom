defmodule Loom.RingLineTest do
  use ExUnit.Case, async: true
  alias Loom.RingLine, as: Line

  defp sample(line, opts \\ []) do
    # Independent work heads may finish on the same frame.
    observed =
      Line.schedule(line)
      |> Enum.map_join(";", fn r -> "#{r.op},#{r.ms},#{Keyword.get(opts, :gap, 0)}" end)

    id = Line.id()

    %{
      at: 180_000,
      owners: %{id => Keyword.get(opts, :owner, :physics)},
      entities: %{
        id => %{
          "fields" => %{
            "progress" => Keyword.get(opts, :progress, observed),
            "order" => Keyword.get(opts, :order, Line.order(line))
          }
        }
      }
    }
  end

  test "only live in-tolerance evidence for the assigned work can advance the ledger" do
    first = Line.initial()
    assert Enum.count(Line.schedule(first), &(&1.ms > 0)) >= 12

    for opts <- [[gap: 1501], [owner: :host], [progress: "truncated"], [order: "stale"]] do
      assert {^first, _} = Line.observe(first, sample(first, opts), false)
    end

    proof = sample(first)
    assert {next, _} = Line.observe(first, proof, false)
    assert next.steps[1] == -1
    assert next.steps[0] == 1
    assert {^next, _} = Line.observe(next, proof, false)
    assert {cleared, _} = Line.observe(next, sample(next, owner: :host), true)
    assert cleared.steps[1] == 0
    refute Map.has_key?(cleared.receipts, {1, 0})
  end

  test "the whole line can close with unique evidence, correct shared nodes and no reassignment in motion" do
    initial = Line.initial()
    assert Line.trays() |> Enum.uniq() |> length() == 29

    final =
      Enum.reduce(1..180, initial, fn _, line ->
        {next, _} = Line.observe(line, sample(line), true)
        assert byte_size(Line.order(line)) <= 1024
        for {i, op} <- line.held, next.steps[i] == op, do: assert(next.held[i] == op)
        next
      end)

    assert Enum.all?(final.steps, fn {_, op} -> op == Line.total() end)

    for i <- -23..1, n <- 0..45 do
      assert Map.has_key?(final.receipts, {i, n}) ==
               (n >= initial.steps[i] and Line.required?(i, n))
    end

    assert {^final, _} = Line.observe(final, sample(final), true)
  end
end
