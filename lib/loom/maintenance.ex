defmodule Loom.Maintenance do
  @moduledoc """
  S01 and S02 share their service arms with mail traffic. One small team
  tends the exterior proof rack. Travel and completed work require receipts.
  Persist the current leg and the interrupted order together in the watch.
  """
  alias Loom.{Argosy, Propellant, Vehicle, FuelTank, Mass}
  @welder "welder-01"
  @drones ~w(dt-01 dt-02 dt-03)
  @keys [@welder | @drones]
  @inbound ~w(gallery descend dock)
  @outbound ~w(unplug withdraw rise)
  def keys, do: @keys
  def name(@welder), do: "Welder 01"
  def name("dt-" <> n), do: "DT-01 / " <> n
  def bay(@welder), do: 1
  def bay(_), do: 2
  def capacity(@welder), do: 6000
  def capacity(_), do: 110
  def dry(@welder), do: 579_000
  def dry(_), do: 4390
  def low(@welder), do: 2400
  def low(_), do: 40
  def rate(@welder), do: 40
  def rate(_), do: 2
  defp low_fuel?(a), do: Mass.at_most?(Vehicle.fuel(a["vehicle"]), Mass.kg(low(a["id"])))
  @spec vehicle(String.t(), non_neg_integer(), non_neg_integer()) :: Vehicle.t()
  def vehicle(k, g, burned),
    do:
      Vehicle.new(
        Mass.kg(dry(k)),
        FuelTank.new(Mass.kg(capacity(k)), Mass.grams(g)),
        Mass.grams(burned)
      )

  defp idx(k), do: Enum.find_index(@keys, &(&1 == k))
  def tag(a), do: "#{a["id"]}:#{a["seq"]}"
  defp drone?(a), do: a["id"] in @drones
  def member?(a), do: drone?(a) and a["step"] in ~w(transit engage retreat rest)
  defp lane(a), do: if(a["step"] in (@inbound ++ @outbound ++ ["pump"]), do: bay(a["id"]))

  @doc """
  Close the commissioning exercise once. Keep metered burn, transfers and
  signed receipts. The ring foreman now owns the seam and freight work.
  """
  def decommission(w) do
    Enum.reduce(w.maintenance, w, fn
      {_, %{"step" => "retired"}}, state ->
        state

      {_, a}, state ->
        closed =
          a
          |> Map.drop(["holding"])
          |> Map.merge(%{"next" => nil, "requested" => nil, "pump" => nil})

        move(state, closed, "retired", w.at)
    end)
  end

  def job(%{"step" => "retired"}), do: "Commissioning log"

  def job(a) do
    n = rem(a["jobs"], 2)

    if drone?(a),
      do: "Proof pad #{idx(a["id"])}#{if n == 0, do: "A", else: "B"}",
      else: "Weld seam #{if n == 0, do: "A", else: "B"}"
  end

  def install(%{maintenance: m} = w) when map_size(m) > 0, do: w

  def install(w) do
    units =
      Map.new(@keys, fn k ->
        initial = Enum.at([2410, 36, 106, 94], idx(k))

        a = %{
          "id" => k,
          "seq" => 1,
          "step" => "engage",
          "vehicle" => vehicle(k, initial * 1000, 0),
          "main_g" => 0,
          "delivered_g" => 0,
          "visits" => 0,
          "jobs" => 0,
          "since" => w.at,
          "next" => nil,
          "requested" => nil,
          "pump" => nil,
          "last" => nil
        }

        {k, a}
      end)

    %{w | maintenance: units}
    |> Loom.Universe.transmit(
      nil,
      "Argosy",
      "S01 seam repair and three load checks commissioned."
    )
    |> advance(w.at)
  end

  defp pad(a, n) do
    if drone?(a),
      do: [81 + 13 * idx(a["id"]), -138 - 19 * n, 73],
      else: [135, -66 - 22 * n, 84.79]
  end

  defp approach(a, n) do
    [x, y, z] = pad(a, n)
    if drone?(a), do: [x, y, 61], else: [159, y, z]
  end

  def goal(a) do
    n = rem(a["jobs"], 2)
    [x, y, z] = if drone?(a), do: [5.73, -210.6495, -0.18], else: [39, 5.0505, -0.18]
    out = if drone?(a), do: 100, else: 140
    high = if drone?(a), do: 61, else: 84.79

    case a["step"] do
      "engage" -> pad(a, n)
      "retreat" -> approach(a, 1 - n)
      s when s in ~w(gallery rise) -> [out, y, high]
      s when s in ~w(descend withdraw) -> [out, y, z]
      s when s in ~w(dock pump unplug) -> [x, y, z]
      _ -> a["holding"] || approach(a, n)
    end
  end

  def initial(a, now) do
    k = a["id"]
    [x, y, z] = goal(a)
    # Begin just outside the assigned work face. Never reset a recovered body.
    p =
      case a["step"] do
        "engage" when k == @welder -> [x + 10, y, z]
        "engage" -> [x, y, z - 5]
        _ -> [x, y, z]
      end

    h = :math.sqrt(0.5)

    %{
      "entity_id" => k,
      "type" => "works",
      "schema" => 1,
      "group" => k,
      "rev" => 0,
      "binding" => "spawn_if_missing",
      "motion" => %{
        "p" => p,
        "v" => [0, 0, 0],
        "w" => [0, 0, 0],
        "q" => if(k == @welder, do: [0, 0, h, h], else: [0, 0, 0, 1]),
        "at" => now,
        "frame" => "world",
        "origin" => 0,
        "sleeping" => false
      },
      "fields" =>
        Map.merge(fields(a), %{
          "meter" => Mass.to_grams(a["vehicle"].burned) / 1000,
          "main" => a["main_g"] / 1000
        })
    }
  end

  def fields(a) do
    k = a["id"]

    %{
      "order" =>
        Enum.join(
          [
            tag(a),
            idx(k),
            a["step"],
            Mass.to_kg(Vehicle.fuel(a["vehicle"])),
            Mass.to_kg(a["vehicle"].dry_mass),
            lane(a) || 0,
            a["jobs"],
            a["visits"]
          ] ++
            goal(a),
          "/"
        )
    }
  end

  def customers(w) do
    for {k, a} <- w.maintenance, a["step"] == "waiting" or lane(a) != nil do
      phase =
        case a["step"] do
          "waiting" -> :waiting
          "pump" -> :fueling
          s when s in @outbound -> :departing
          _ -> :approaching
        end

      %Loom.BerthRegister.Entry{
        kind: :maintenance,
        id: k,
        phase: phase,
        hangar_id: lane(a),
        lanes: [bay(k)],
        requested_at: a["requested"],
        due_at: nil,
        amount:
          if(phase == :fueling,
            do: Vehicle.fuel_needed(a["vehicle"]),
            else: a["vehicle"].tank.capacity
          )
      }
    end
  end

  defp put(w, a), do: put_in(w.maintenance[a["id"]], a)

  defp move(w, a, s, t, msg \\ nil) do
    b = %{a | "step" => s, "seq" => a["seq"] + 1, "since" => t}
    w = put(%{w | at: max(t, w.at)}, b)
    if msg, do: Loom.Universe.transmit(w, nil, name(a["id"]), msg), else: w
  end

  def assign(w, k),
    do: move(w, w.maintenance[k], "gallery", w.at, "H0#{bay(k)} assigned. Leaving the rack.")

  @spec meter(Loom.Universe.t(), map()) :: Loom.Universe.t()
  def meter(w, entities) do
    Enum.reduce(w.maintenance, w, fn {k, a}, acc ->
      case entities[k] do
        %{"fields" => %{"meter" => total, "main" => main}}
        when is_number(total) and total >= 0 and is_number(main) and main >= 0 ->
          put(acc, %{
            a
            | "vehicle" => Vehicle.meter(a["vehicle"], Mass.kg(total)),
              "main_g" => max(a["main_g"], Propellant.grams(main))
          })

        _ ->
          acc
      end
    end)
  end

  defp pump(w, %{"pump" => stamp, "id" => k} = a, t) when is_integer(stamp) and t > stamp do
    missing = Vehicle.fuel_needed(a["vehicle"])
    pump = Loom.Pump.new(Mass.kg(rate(k)))
    amount = Loom.Pump.amount(pump, t - stamp, missing, w.argosy.tank.contents.remaining)
    g = Mass.to_grams(amount)

    a = %{
      a
      | "vehicle" => Vehicle.refuel(a["vehicle"], amount),
        "delivered_g" => a["delivered_g"] + g,
        "pump" => t
    }

    next = Argosy.dispense(w, amount, t)

    if amount == missing,
      do:
        move(
          next,
          %{a | "pump" => nil, "visits" => a["visits"] + 1},
          "unplug",
          t,
          "Full. Disconnecting before departure."
        ),
      else: put(next, a)
  end

  defp pump(w, _, _), do: w

  def advance(%{maintenance: m} = w, _) when map_size(m) == 0, do: w

  def advance(w, t) do
    w =
      Enum.reduce(@keys, w, fn k, state ->
        a = state.maintenance[k]

        cond do
          a["step"] == "pump" ->
            pump(state, a, t)

          a["step"] == "rest" and a["next"] <= t and not low_fuel?(a) ->
            move(state, Map.delete(a, "holding"), "transit", t, "Called to #{job(a)}.")

          true ->
            state
        end
      end)

    # A drone finishes a locked test before leaving. Release only one at a time.
    w =
      Enum.reduce(@keys, w, fn k, state ->
        a = state.maintenance[k]
        others = Enum.count(state.maintenance, fn {_, b} -> member?(b) end)

        if a["step"] in ~w(transit rest) and low_fuel?(a) and
             (not drone?(a) or others == 3) do
          move(
            state,
            %{a | "requested" => t},
            "waiting",
            t,
            "Low fuel. Holding #{job(a)} for a return visit."
          )
        else
          state
        end
      end)

    if Enum.any?(w.maintenance, fn {_, a} -> a["step"] == "waiting" end),
      do: w |> Argosy.assign_hangars() |> Loom.Flight.hold(),
      else: w
  end

  defp aligned?(a, m) do
    [qx, qy, qz, qw] = m["q"]
    target = if drone?(a), do: abs(qw), else: abs((qw + qz) / :math.sqrt(2))
    target > 0.99999 and abs(qx) + abs(qy) < 0.006
  end

  defp norm2(v), do: Enum.sum(Enum.map(v, &(&1 * &1)))

  def confirm(w, k, tag, m, t) do
    a = w.maintenance[k]

    # 110 kN s at the proof engine's 82 km/s exhaust speed, in grams.
    # A static, aligned drone cannot sign off the next pad on a previous burn.
    loaded =
      a &&
        (not drone?(a) or a["step"] != "engage" or
           a["main_g"] - (a["signed_main_g"] || 0) >= 1341)

    if loaded && a["step"] != "retired" && tag(a) == tag && aligned?(a, m) &&
         norm2(Enum.zip_with(m["p"], goal(a), &-/2)) < 0.04 * 0.04 &&
         norm2(m["v"]) < 0.015 * 0.015 && norm2(m["w"]) < 0.0001 do
      case a["step"] do
        "waiting" ->
          :hold

        "rest" ->
          :hold

        "pump" ->
          :hold

        "engage" ->
          receipt = %{
            "job" => job(a),
            "at" => t,
            "order" => tag,
            "main_g" => a["main_g"] - (a["signed_main_g"] || 0)
          }

          fixtures = Map.put(a["fixtures"] || %{}, job(a), receipt)

          done =
            Map.merge(a, %{
              "last" => receipt,
              "fixtures" => fixtures,
              "signed_main_g" => a["main_g"],
              "jobs" => a["jobs"] + 1,
              "next" => t + if(drone?(a), do: 300, else: 1500)
            })

          move(w, done, "retreat", t, "#{job(a)} complete. Clearing the fixture.")

        "retreat" ->
          move(w, Map.put(a, "holding", goal(a)), "rest", t)

        "transit" ->
          move(w, a, "engage", t)

        "gallery" ->
          move(w, a, "descend", t)

        "descend" ->
          move(w, a, "dock", t)

        "dock" ->
          move(w, %{a | "pump" => t}, "pump", t, "Coupling seated. Transfer authorized.")

        "unplug" ->
          move(w, a, "withdraw", t)

        "withdraw" ->
          move(w, a, "rise", t)

        "rise" ->
          move(
            update_in(w.argosy.departures, &(&1 + 1)),
            Map.delete(%{a | "requested" => nil}, "holding"),
            "returning",
            t,
            "Lane clear. Returning to #{job(a)}."
          )
          |> Argosy.assign_hangars()
          |> Loom.Flight.hold()

        "returning" ->
          move(w, a, "engage", t, "Back on station. Resuming #{job(a)}.")
      end
      |> case do
        :hold -> :hold
        next -> {:ok, advance(next, t)}
      end
    else
      :hold
    end
  end
end
