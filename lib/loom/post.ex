defmodule Loom.Post do
  @moduledoc """
  A stop has one numbered transfer head per skiff. Custody is exclusive:
  each serial starts at A, travels in its assigned hull and ends at B.
  The receipt counter and pickup time survive visits to the fuel quay.
  """
  alias Loom.{Argosy, Directive, Payload}

  def serial(s), do: s.deliveries + 1
  def label(s), do: s.directive.payload_id
  def loaded?(s), do: match?(%Payload{}, s.payload)
  def cargo_kg(%{payload: nil}), do: 0
  def cargo_kg(s), do: s.payload.mass_kg
  def parcel(w, s), do: s.payload || Map.fetch!(w.post_a, label(s))
  def stop(%{directive: nil}), do: nil
  def stop(s), do: if(loaded?(s), do: s.directive.destination, else: s.directive.pickup)

  # The desk seeds one short, repeatable job per courier. Identity and mass are
  # fixed when a parcel is issued. An interrupted visit never draws a new job.
  def dispatch(w), do: Enum.reduce(w.skiffs, w, &issue/2)

  defp issue(%{directive: nil} = s, w) do
    number = "#{s.id}-#{serial(s) |> Integer.to_string() |> String.pad_leading(4, "0")}"
    kg = if s.picked_at, do: 12, else: Enum.at([96, 72, 144], rem(s.id + serial(s) - 2, 3))
    parcel = %Payload{id: "P" <> number, mass_kg: kg}
    order = %Directive{id: "D" <> number, payload_id: parcel.id, pickup: "A", destination: "B"}

    if s.picked_at do
      # Upgrade a pre-manifest snapshot mid-flight.
      Argosy.replace(w, %{s | directive: order, payload: parcel})
    else
      Argosy.replace(%{w | post_a: Map.put(w.post_a, parcel.id, parcel)}, %{s | directive: order})
    end
  end

  defp issue(_, w), do: w

  def home(s), do: s.last_bay || if(s.id <= 4, do: 1, else: 4)

  def racks(id) do
    y = 343 + 18 * (id - 1)
    %{"A" => [-18, y, 26], "B" => [-164, y, 26]}
  end

  def destination(s), do: List.to_tuple(racks(s.id)[stop(s)])
  def task(s), do: if(loaded?(s), do: "Deliver at #{stop(s)}", else: "Collect at #{stop(s)}")

  def contact?(%{phase: :on_route} = s, event, motion) do
    {x, y, z} = destination(s)
    [px, py, pz] = motion["p"]
    [vx, vy, vz] = motion["v"]
    [_, _, qz, qw] = motion["q"]
    axis = if home(s) <= 3, do: qz, else: qw

    event == if(loaded?(s), do: "delivered", else: "collected") and
      abs(axis) > 0.9999 and abs(px - x) < 0.12 and abs(py - y) < 0.12 and abs(pz - z) < 0.12 and
      vx * vx + vy * vy + vz * vz < 0.0036
  end

  def contact?(_, _, _), do: false

  def settle(w, %{phase: :on_route, payload: nil, picked_at: nil} = s, "collected", t) do
    id = label(s)

    case Map.pop(w.post_a, id) do
      {%Payload{id: ^id} = parcel, remaining} ->
        next = %{s | picked_at: t, payload: parcel}

        {:ok,
         %{w | at: t, post_a: remaining}
         |> Argosy.replace(next)
         |> Argosy.transmit(
           s.id,
           "Post A",
           "#{id} collected by Skiff #{s.id}. Bound for #{stop(next)}."
         )}

      _ ->
        :hold
    end
  end

  def settle(
        w,
        %{phase: :on_route, payload: %Payload{id: id}, directive: %Directive{payload_id: id}} = s,
        "delivered",
        t
      ) do
    next = %{
      s
      | deliveries: serial(s),
        picked_at: nil,
        delivered_at: t,
        payload: nil,
        directive: nil
    }

    # B clears its incoming tray between jobs. Retain the latest receipt
    # per lane and a running count rather than an unbounded archive.
    received = %{w | at: t, post_b: Map.put(w.post_b, to_string(s.id), s.payload)}

    {:ok,
     issue(next, received)
     |> Argosy.transmit(
       s.id,
       "Post B",
       "#{id} received from Skiff #{s.id}. Returning empty to A."
     )}
  end

  def settle(_, _, _, _), do: :hold
end
