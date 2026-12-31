defmodule Loom.ForecastTest do
  use ExUnit.Case, async: true
  alias Loom.{Forecast}

  test "Skiff 07 waits until departure and fuel already promised cannot be allocated again" do
    projection = Forecast.project(Loom.Universe.new(0), 0)
    assert [{:waiting, 0, 41}, {:approaching, 41, 11} | _] = Enum.at(projection.tracks, 6)
    assert %{stock: 48_000, available: 47_610, queued: 2} = hd(projection.samples)
    assert %{stock: 47_960, available: 47_610} = Enum.at(projection.samples, 31)
    assert %{stock: 46_970, departures: 15} = List.last(projection.samples)

    for spans <- projection.tracks do
      assert Enum.sum(Enum.map(spans, &elem(&1, 2))) == projection.seconds
    end
  end

  test "all lanes stay clear when the next caller needs more than the remaining fuel" do
    projection = Forecast.project(Loom.Universe.new(0), 8000)
    assert Enum.uniq(projection.samples) |> length() == 1
    assert %{queued: 8, stock: 30, available: 30} = hd(projection.samples)
  end
end
