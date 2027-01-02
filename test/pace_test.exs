defmodule Loom.PaceTest do
  use ExUnit.Case, async: true
  alias Loom.{MailRun, Pace, Refueling, Universe}

  @flying MapSet.new([1])

  defp ship(deliveries, activity \\ %MailRun{}) do
    s = hd(Universe.new(0).skiffs)
    %{s | deliveries: deliveries, activity: activity}
  end

  defp fly(book, ship, seconds, flying \\ @flying) do
    Enum.reduce(1..seconds, book, fn _, {book, t} ->
      {Pace.observe(book, [ship], flying, t + 1), t + 1}
    end)
  end

  # Runs of the same leg, each begun by finishing the one before.
  defp flown(lengths) do
    lengths
    |> Enum.with_index(1)
    |> Enum.reduce({%Pace{}, 0} |> fly(ship(0), 5), fn {seconds, n}, book ->
      fly(book, ship(n), seconds + 1)
    end)
  end

  test "a leg stands out only a minute after the slowest recent one" do
    book = flown([600, 700, 900]) |> fly(ship(4), 960)
    assert Pace.slow(elem(book, 0), 1) == nil
    {book, _} = fly(book, ship(4), 1)
    assert %{stop: "A", seconds: 960, usual: {600, 900}} = Pace.slow(book, 1)
  end

  test "time without a pilot is not flight, so a long pause makes nobody late" do
    {book, _} = flown([600, 700, 900]) |> fly(ship(4), 500) |> fly(ship(4), 40_000, MapSet.new())
    assert book.legs[1].seconds < 500
    assert Pace.slow(book, 1) == nil
  end

  test "two finished legs are too few to call anything usual" do
    {book, _} = flown([600, 700]) |> fly(ship(3), 5_000)
    assert Pace.slow(book, 1) == nil
  end

  test "a leg already under way when Loom starts is never judged or remembered" do
    {book, t} = {%Pace{}, 0} |> fly(ship(0), 9_000)
    assert Pace.slow(book, 1) == nil
    {book, _} = fly({book, t}, ship(1), 1)
    assert book.flown == %{}
  end

  test "a fuel stop begins a new leg, kept apart from those between posts" do
    visit = Refueling.request(0)
    {book, _} = flown([600, 700, 900]) |> fly(ship(4, visit), 300) |> fly(ship(4), 2_000)
    assert book.legs[1].start == :hangar
    assert Pace.slow(book, 1) == nil
  end
end
