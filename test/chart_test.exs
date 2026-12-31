defmodule Loom.ChartTest do
  use ExUnit.Case
  alias Loom.{Chart, Post}

  defp update(t, owner) do
    %{
      owners: %{"skiff-01" => owner},
      entities: %{
        "skiff-01" => %{
          "type" => "skiff",
          "motion" => %{"p" => [t, 4, 26], "v" => [1, 0, 0], "q" => [0, 0, 0, 1]}
        }
      }
    }
  end

  test "survey shares the contact coordinates and presents only motion with authority" do
    world = Loom.Universe.new(0)
    initial = Chart.snapshot(world, nil)
    assert Enum.all?(initial.ships, &is_nil(&1.p))
    assert List.first(initial.bays) == [3.96, -3.38, -0.16]
    assert List.last(initial.bays) == [-185.96, -419.38, -0.16]

    for ship <- world.skiffs do
      dock = Enum.at(initial.racks, ship.id - 1)
      assert dock["A"] == Tuple.to_list(Post.destination(ship))

      assert dock["B"] ==
               Tuple.to_list(
                 Post.destination(put_in(ship.cargo.payload, Post.parcel(world, ship)))
               )
    end

    assert [%{live: true, p: [22.0, 4.0, 26.0]} | _] =
             Chart.snapshot(world, update(22, :physics)).ships

    assert [%{live: false, p: [22.0, 4.0, 26.0]} | _] =
             Chart.snapshot(world, update(22, :hold)).ships
  end

  test "the motion trail is bounded and interrupted on loss of authority" do
    Chart.start()
    for t <- 0..650, do: Chart.sample(update(t, :physics), t)
    assert length(Chart.track(1)) == 150
    Chart.sample(update(651, :hold), 651)
    Chart.sample(update(652, :hold), 652)
    Chart.sample(update(654, :physics), 654)
    assert [[650, _], [651, nil], [654, [654.0, 4.0, 26.0]]] = Enum.take(Chart.track(1), -3)
    assert Chart.track(2) == []
  end
end
