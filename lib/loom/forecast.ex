defmodule Loom.Forecast do
  @moduledoc """
  A three-minute projection of an observed shift including booked ice and no manual deliveries.
  Only the immutable input is used. The watch and its clock keep running independently.
  """
  alias Loom.BerthRegister
  @seconds 180
  @type sample :: %{
          stock: non_neg_integer(),
          available: non_neg_integer(),
          departures: non_neg_integer(),
          queued: non_neg_integer(),
          phases: [Loom.Skiff.phase()]
        }
  @type t :: %{
          at: integer(),
          seconds: pos_integer(),
          samples: [sample()],
          tracks: [[{Loom.Skiff.phase(), integer(), integer()}]]
        }

  @doc "Sample each second and group consecutive seconds in the same phase for each vessel."
  @spec project(Loom.Universe.t(), integer()) :: t()
  def project(world, now) do
    start = max(now, world.at)

    {samples, _} =
      Enum.map_reduce(0..@seconds, world, fn offset, previous ->
        step =
          if System.get_env("LOOM_FLIGHT_KEY"),
            do: Loom.Flight.advance(previous, start + offset),
            else: Loom.Timetable.advance(previous, start + offset)

        {sample(step), step}
      end)

    tracks =
      samples
      |> Enum.take(@seconds)
      |> Enum.map(& &1.phases)
      |> Enum.zip_with(&intervals/1)

    %{at: start, seconds: @seconds, samples: samples, tracks: tracks}
  end

  defp sample(world) do
    %{
      stock: world.argosy.gauge.fuel_kg,
      available:
        world.argosy.gauge.fuel_kg - BerthRegister.promised_kg(BerthRegister.customers(world)),
      departures: world.argosy.departures,
      queued: length(BerthRegister.queue(BerthRegister.customers(world))),
      phases: Enum.map(world.skiffs, & &1.activity.phase)
    }
  end

  defp intervals(phases) do
    phases
    |> Enum.with_index()
    |> Enum.chunk_by(&elem(&1, 0))
    |> Enum.map(fn [{phase, start} | _] = group -> {phase, start, length(group)} end)
  end
end
