defmodule Loom.Chart do
  @moduledoc """
  Read-only survey in the Unreal quay frame, in metres. Archive one point per
  two seconds in memory, with gaps whenever physics authority lapses.
  """
  alias Loom.{Flight, Post}
  @seconds 300

  def start, do: :ets.new(__MODULE__, [:named_table, :protected, read_concurrency: true])

  def sample(%{owners: owners, entities: entities}, now) do
    for {key, %{"type" => "skiff", "motion" => %{"p" => p}}} <- entities do
      live = owners[key] == :physics
      {last, points} = read(key)

      if not live or now - last >= 2 do
        recent = Enum.take_while(points, fn {time, _} -> now - time < @seconds end)

        points =
          cond do
            live -> [{now, xyz(p)} | recent]
            match?([{_, nil} | _], recent) or recent == [] -> recent
            true -> [{now, nil} | recent]
          end

        :ets.insert(__MODULE__, {key, now, points})
      end
    end
  end

  defp read(key) do
    case :ets.lookup(__MODULE__, key) do
      [{_, t, points}] -> {t, points}
      [] -> {-2, []}
    end
  rescue
    ArgumentError -> {-2, []}
  end

  def track(id) do
    {_, points} = read(Flight.id(id))
    points |> Enum.reverse() |> Enum.map(fn {time, p} -> [time, p] end)
  end

  def snapshot(world, status) do
    ships =
      for s <- world.skiffs do
        key = Flight.id(s.id)
        m = get_in(status, [:entities, key, "motion"])
        active = get_in(status, [:owners, key]) == :physics && m != nil

        %{
          id: s.id,
          live: active,
          p: m && xyz(m["p"]),
          v: m && xyz(m["v"]),
          q: m && m["q"],
          phase: s.activity.phase,
          bay: Loom.Skiff.berth(s),
          stop: Post.stop(s),
          cargo: Post.loaded?(s),
          home: Post.rack_approach(s)
        }
      end

    %{
      ships: ships,
      bays: Enum.map(1..6, &seat/1),
      racks: Enum.map(world.skiffs, &Post.racks(&1.id))
    }
  end

  def seat(id) do
    {x, y, sign} = Flight.seat(id)
    [x + sign * 3.96, y - 3.38, -0.16]
  end

  defp xyz(values), do: Enum.map(values, &(round(&1 * 100) / 100))
end
