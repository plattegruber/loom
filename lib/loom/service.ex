defmodule Loom.Service do
  @moduledoc """
  D07's first bunkering order. The signed-off S03 wrist is in H03.
  The station snapshot owns the queue entry, phase and transferred grams.
  ActorSync mirrors this order and owns the cumulative burn and motion.
  """
  alias Loom.Argosy
  @order_g 12_000_000
  @rate_g 40_000
  @steps ~w(outside gallery descend approach fueling disconnect withdraw rise outbound ready)
  @dock [2.4, -415.9795, 0.0]
  @gates %{
    "outside" => [75.0, 340.0, 55.0],
    "gallery" => [75.0, -415.9795, 55.0],
    "descend" => [75.0, -415.9795, 0.0],
    "approach" => @dock,
    "disconnect" => @dock,
    "withdraw" => [75.0, -415.9795, 0.0],
    "rise" => [75.0, -415.9795, 55.0],
    "outbound" => [75.0, 340.0, 55.0]
  }
  def order_g, do: @order_g
  def rate, do: div(@rate_g, 1000)
  def get(w), do: w.argosy.stern && w.argosy.stern["service"]
  defp set(w, s), do: put_in(w.argosy.stern["service"], s)
  def destination("waiting"), do: [-1, 340, 55]
  def destination("fueling"), do: @dock
  def destination("ready"), do: @gates["outbound"]
  def destination(step), do: Map.fetch!(@gates, step)
  defp norm(v), do: Enum.sum(Enum.map(v, &(&1 * &1)))

  def customer(%{expedition: %{"step" => "away"}}), do: []

  def customer(w) do
    case get(w) do
      nil ->
        []

      %{"step" => step} = s ->
        phase =
          cond do
            step == "waiting" -> :waiting
            step == "fueling" -> :fueling
            step in ~w(disconnect withdraw rise) -> :departing
            step in ~w(outbound ready) -> :on_route
            true -> :approaching
          end

        [
          %Loom.BerthRegister.Entry{
            kind: :dredger,
            id: :dredger,
            phase: phase,
            requested_at: s["requested"],
            lanes: [3],
            hangar_id: if(phase in [:approaching, :fueling, :departing], do: 3),
            due_at: if(phase == :fueling, do: s["pump_at"] + ceil(s["remaining"] / @rate_g)),
            amount: Loom.Mass.grams(s["remaining"])
          }
        ]
    end
  end

  def assign(w) do
    w
    |> set(%{get(w) | "step" => "outside"})
    |> Loom.Universe.transmit(nil, "Argosy", "Dredger 07, H03 reserved. Join the outer lane.")
  end

  # A report is scoped to one order and one exact gate. Reject duplicates
  # even if the same waypoint is visited again on the way out.
  def confirm(w, visit, expected, motion, t) do
    s = get(w)
    step = if s, do: s["step"], else: "request"
    target = if step == "request", do: [-1.0, 340.0, 55.0], else: @gates[step]
    tight = step in ["approach", "disconnect"]
    [_, _, qz, qw] = motion["q"]
    cosine = if step == "request", do: abs(qz), else: abs(qz + qw) / :math.sqrt(2)

    with true <-
           w.argosy.stern != nil and w.argosy.stern["phase"] == "clear" and
             w.argosy.stern["visit"] == visit,
         true <- step == expected and is_list(target),
         true <-
           norm(Enum.zip_with(motion["p"], target, &Kernel.-/2)) <
             if(tight, do: 0.0001, else: 0.0625),
         true <- norm(motion["v"]) < if(tight, do: 0.000004, else: 0.0016),
         true <- cosine > 0.9999999 and norm(motion["w"]) < 1.0e-8 do
      {:ok, transition(%{w | at: max(w.at, t)}, s, step, t)}
    else
      _ -> :hold
    end
  end

  defp transition(w, nil, "request", t) do
    w
    |> set(%{"step" => "waiting", "remaining" => @order_g, "requested" => t, "pump_at" => nil})
    |> Loom.Universe.transmit(
      nil,
      "Dredger 07",
      "Requesting 12,000 kg at H03. Standing by off axis."
    )
    |> Argosy.assign_hangars()
    |> Loom.Flight.hold()
  end

  defp transition(w, s, step, t) do
    next = Enum.at(@steps, Enum.find_index(@steps, &(&1 == step)) + 1)
    w = set(w, %{s | "step" => next, "pump_at" => if(next == "fueling", do: t)})

    case next do
      "fueling" ->
        Loom.Universe.transmit(
          w,
          nil,
          "Dredger 07",
          "H03 coupling sealed. Receiving #{rate()} kg/s."
        )

      "withdraw" ->
        Loom.Universe.transmit(w, nil, "Argosy", "Wrist stowed. Dredger 07 clear to back out.")

      "outbound" ->
        w
        |> Loom.Universe.transmit(nil, "Dredger 07", "Clear of H03. Returning to the outer lane.")
        |> Argosy.assign_hangars()
        |> Loom.Flight.hold()

      "ready" ->
        Loom.Universe.transmit(
          w,
          nil,
          "Dredger 07",
          "On station. Sail folded. Awaiting beam clearance."
        )

      _ ->
        w
    end
  end

  def pump(w, t) do
    case get(w) do
      %{"step" => "fueling", "pump_at" => at, "remaining" => need} = s when t > at ->
        pump = Loom.Pump.new(Loom.Mass.grams(@rate_g))

        amount =
          Loom.Pump.amount(pump, t - at, Loom.Mass.grams(need), w.argosy.tank.contents.remaining)

        g = Loom.Mass.to_grams(amount)
        w = Argosy.dispense(w, amount, t)

        if g == need do
          w
          |> set(%{s | "step" => "disconnect", "remaining" => 0, "pump_at" => nil})
          |> Loom.Universe.transmit(
            nil,
            "Argosy",
            "Dredger 07, 12,000 kg delivered. Pump closed. Hold for disconnection."
          )
        else
          set(w, %{s | "remaining" => need - g, "pump_at" => t})
        end

      _ ->
        w
    end
  end

  def suffix(w) do
    case get(w) do
      nil -> ""
      s -> "/#{s["step"]}/#{@order_g - s["remaining"]}"
    end
  end
end
