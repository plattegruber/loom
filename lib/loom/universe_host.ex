defmodule Loom.UniverseHost do
  @moduledoc """
  One live ActorSync world. Coordinates are metres in Argosy's existing frame.
  The foreman and the mechanical fits still use the Ring Eight datum.
  """
  @behaviour ActorSync.Host
  alias Loom.{Flight, RingHost, RingLine, RingWatch, OldTown}

  def ring_origin, do: [0, -25_000, 0]
  def ring_ids, do: [RingHost.id(), RingLine.id(), OldTown.id()]

  def types do
    chord = RingHost.options(nil, nil)[:types]["chord"]
    bare = %{chord | events: %{}}
    %{"chord" => chord, "workfront" => bare, "dipole" => bare}
  end

  defp translate(e, sign) do
    update_in(e, ["motion", "p"], fn p ->
      Enum.zip_with(p, ring_origin(), fn x, d -> x + sign * d end)
    end)
  end

  def local(status) do
    entities =
      Map.new(ring_ids(), fn id -> {id, translate(Map.fetch!(status.entities, id), -1)} end)

    %{status | entities: entities}
  end

  @impl true
  def load(file) do
    RingWatch.prepare()
    data = Flight.load(file)
    ids = ring_ids()

    case Enum.count(ids, &Map.has_key?(data.entities, &1)) do
      0 ->
        legacy = String.replace_suffix(file, ".flight", ".ring.flight")
        if legacy == file, do: raise("Unknown flight store")
        front = RingHost.load({legacy, :workfront})

        if Map.get(front, :world, "ring-eight") != "ring-eight" or
             Enum.sort(Map.keys(front.entities)) != Enum.sort(ids),
           do: raise("Unexpected Ashgrove store")

        # Do not revive the old peer's grants, sessions, or packet numbers.
        # IDs and the last authoritative pose and fields survive the move.
        rev = Map.get(data, :rev, 0)

        arrivals =
          Map.new(ids, fn id ->
            {id, front.entities[id] |> translate(1) |> Map.put("rev", rev)}
          end)

        %{data | entities: Map.merge(data.entities, arrivals)}

      3 ->
        data

      _ ->
        raise "Partial Ashgrove import. Refusing to overwrite a live entity"
    end
  end

  @impl true
  def save(file, data), do: Flight.save(file, data)
  @impl true
  def advance(e, now, reason), do: Flight.advance(e, now, reason)
  @impl true
  def report(d, %{"entity_id" => "r8-" <> _} = message, mode) do
    case RingHost.report(local(d), message, mode) do
      {:patch, _, _} = receipt -> receipt
      {_, reason} -> {d, reason}
    end
  end

  def report(d, message, mode), do: Flight.report(d, message, mode)
end
