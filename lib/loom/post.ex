defmodule Loom.Post do
  @moduledoc """
  A stop has one numbered transfer head per skiff. Custody is exclusive:
  each serial starts at A, travels in its assigned hull and ends at B.
  The receipt counter and pickup time survive visits to the fuel quay.
  """
  alias Loom.{CargoHold, Delivery, Directive, Mass, Payload, Skiff, Universe}

  @spec serial(Skiff.t()) :: pos_integer()
  def serial(s), do: s.deliveries + 1
  @spec label(Skiff.t()) :: String.t()
  def label(s), do: s.current_delivery.directive.payload_id
  @spec loaded?(Skiff.t()) :: boolean()
  def loaded?(s), do: match?(%Payload{}, s.cargo.payload)
  @spec cargo_kg(Skiff.t()) :: number()
  def cargo_kg(s), do: Mass.to_kg(CargoHold.mass(s.cargo))
  @spec parcel(Universe.t(), Skiff.t()) :: Payload.t()
  def parcel(w, s), do: s.cargo.payload || Map.fetch!(w.post_a, label(s))
  @spec stop(Skiff.t()) :: String.t() | nil
  def stop(%{current_delivery: nil}), do: nil

  def stop(s),
    do:
      if(loaded?(s),
        do: s.current_delivery.directive.destination,
        else: s.current_delivery.directive.pickup
      )

  # The desk seeds one short, repeatable job per courier. Identity and mass are
  # fixed when a parcel is issued. An interrupted visit never draws a new job.
  @spec dispatch(Universe.t()) :: Universe.t()
  def dispatch(w), do: Enum.reduce(w.skiffs, w, &issue/2)

  defp issue(%{current_delivery: nil} = s, w) do
    number = "#{s.id}-#{serial(s) |> Integer.to_string() |> String.pad_leading(4, "0")}"
    kg = Enum.at([96, 72, 144], rem(s.id + serial(s) - 2, 3))
    parcel = %Payload{id: "P" <> number, mass: Mass.kg(kg)}
    order = %Directive{id: "D" <> number, payload_id: parcel.id, pickup: "A", destination: "B"}

    Universe.replace(%{w | post_a: Map.put(w.post_a, parcel.id, parcel)}, %{
      s
      | current_delivery: %Delivery{directive: order}
    })
  end

  defp issue(_, w), do: w

  @spec rack_approach(Skiff.t()) :: 1..6
  def rack_approach(s), do: s.pilot.rack_approach

  @spec racks(pos_integer()) :: %{String.t() => [integer()]}
  def racks(id) do
    y = 343 + 18 * (id - 1)
    %{"A" => [-18, y, 26], "B" => [-164, y, 26]}
  end

  @spec destination(Skiff.t()) :: {integer(), integer(), integer()}
  def destination(s), do: List.to_tuple(racks(s.id)[stop(s)])
  @spec task(Skiff.t()) :: String.t()
  def task(s), do: if(loaded?(s), do: "Deliver at #{stop(s)}", else: "Collect at #{stop(s)}")

  @spec contact?(Skiff.t(), String.t(), map()) :: boolean()
  def contact?(%{activity: %Loom.MailRun{}} = s, event, motion) do
    {x, y, z} = destination(s)
    [px, py, pz] = motion["p"]
    [vx, vy, vz] = motion["v"]
    [_, _, qz, qw] = motion["q"]
    axis = if rack_approach(s) <= 3, do: qz, else: qw

    event == if(loaded?(s), do: "delivered", else: "collected") and
      abs(axis) > 0.9999 and abs(px - x) < 0.12 and abs(py - y) < 0.12 and abs(pz - z) < 0.12 and
      vx * vx + vy * vy + vz * vz < 0.0036
  end

  def contact?(_, _, _), do: false

  @spec settle(Universe.t(), Skiff.t(), String.t(), integer()) :: {:ok, Universe.t()} | :hold
  def settle(
        w,
        %{
          activity: %Loom.MailRun{},
          cargo: %CargoHold{payload: nil},
          current_delivery: %Delivery{picked_at: nil}
        } = s,
        "collected",
        t
      ) do
    id = label(s)

    case Map.pop(w.post_a, id) do
      {%Payload{id: ^id} = parcel, remaining} ->
        next = %{
          s
          | current_delivery: %{s.current_delivery | picked_at: t},
            cargo: %CargoHold{payload: parcel}
        }

        {:ok,
         %{w | at: t, post_a: remaining}
         |> Universe.replace(next)
         |> Universe.transmit(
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
        %{
          activity: %Loom.MailRun{},
          cargo: %CargoHold{payload: %Payload{id: id}},
          current_delivery: %Delivery{directive: %Directive{payload_id: id}}
        } = s,
        "delivered",
        t
      ) do
    next = %{
      s
      | deliveries: serial(s),
        last_receipt: %Delivery.Receipt{
          payload_id: id,
          picked_at: s.current_delivery.picked_at,
          delivered_at: t
        },
        cargo: %CargoHold{},
        current_delivery: nil
    }

    # B clears its incoming tray between jobs. Retain the latest receipt
    # per lane and a running count rather than an unbounded archive.
    received = %{w | at: t, post_b: Map.put(w.post_b, to_string(s.id), s.cargo.payload)}

    {:ok,
     issue(next, received)
     |> Universe.transmit(
       s.id,
       "Post B",
       "#{id} received from Skiff #{s.id}. Returning empty to A."
     )}
  end

  def settle(_, _, _, _), do: :hold
end
