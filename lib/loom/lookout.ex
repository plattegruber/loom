defmodule Loom.Lookout do
  @moduledoc """
  What the Director can look at next, and what is held up.
  A moment carries a known deadline, a measured distance, or neither. An estimate only
  sorts the list and never leaves this module. Looking changes nothing.
  """
  alias Loom.{BerthRegister, Chart, Mass, Post, Refinery, Service, Skiff}

  defmodule Moment do
    @moduledoc "Something worth seeing. `id` names who it happens to, so a viewer can stay with them."
    @enforce_keys [:id, :subject, :event, :measure]
    defstruct [:id, :subject, :event, :measure, :kg, :parcel, speed: 0.0, rare: true]

    @type t :: %__MODULE__{
            id: String.t(),
            subject: {:skiff, pos_integer()} | :dredger | {:inbound, String.t()} | :ring,
            event: atom() | tuple(),
            measure: :now | {:left, non_neg_integer()} | {:away, float()} | :later,
            kg: number() | nil,
            parcel: String.t() | nil,
            speed: float(),
            rare: boolean()
          }
  end

  # Enough notice to turn the camera and still see it happen.
  @notice 300
  @dock Service.destination("approach")

  @doc "Every moment in sight, soonest first. With flight held, these are the first when it resumes."
  @spec upcoming(map()) :: [Moment.t()]
  def upcoming(%{flight: nil} = sight) do
    for(s <- sight.world.skiffs, m = scheduled(s, sight.now), do: m) |> Enum.sort_by(&soon/1)
  end

  def upcoming(sight) do
    places = Map.new(sight.ships, &{&1.id, &1})
    held = sight.flight == 0

    skiffs =
      for s <- sight.world.skiffs,
          ship = places[s.id],
          ship.p && (held or ship.live),
          m = skiff(s, ship, sight.now),
          do: m

    tug = sight.tug
    dredger = if tug && (held or tug.physics), do: dredger(tug, sight.customers, sight.now)

    inbound =
      sight.incoming
      |> Enum.filter(&(not &1.ready and (held or &1.physics)))
      |> Enum.min_by(& &1.range, fn -> nil end)

    Enum.sort_by(
      skiffs ++
        List.wrap(dredger) ++ List.wrap(inbound && gate(inbound)) ++ ring(sight.line, held),
      &soon/1
    )
  end

  @doc """
  The moment to lead with. Something about to happen comes before something already under way,
  because there is still time to get there. Routine mail leads only when nothing rarer is near.
  """
  @spec lead([Moment.t()]) :: Moment.t() | nil
  def lead(moments) do
    rare = Enum.filter(moments, & &1.rare)

    Enum.find(rare, &(&1.measure != :now and soon(&1) <= @notice)) ||
      Enum.find(rare, &(&1.measure == :now)) || List.first(moments)
  end

  @doc "Who is waiting, for what, and since when. Each reason comes from the rule that holds them."
  @spec held_up(map()) :: [tuple()]
  def held_up(sight) do
    flying = is_integer(sight.flight) and sight.flight > 0

    slow =
      for %{live: true} = s <- sight.ships, leg = Loom.Pace.slow(sight.pace, s.id), flying do
        {:slow, s.id, leg}
      end

    adrift = for %{live: false} = s <- sight.ships, flying, do: s.id
    ready = for %{ready: true} = d <- sight.incoming, flying, do: d.visit
    stern = sight.world.argosy.stern

    queue(sight) ++
      slow ++
      if(adrift == [], do: [], else: [{:not_flying, adrift}]) ++
      if(ready == [], do: [], else: [{:stern, ready, stern && stern["visit"]}]) ++
      if(flying, do: crossing(sight.line), else: [])
  end

  @doc "Work that needs no flight: pumps already connected and lots already in the refinery."
  @spec carries_on(map()) :: [tuple()]
  def carries_on(sight) do
    pumps =
      for c <- sight.customers,
          c.phase == :fueling,
          c.due_at,
          do: {:fills, c.id, c.hangar_id, left(c.due_at, sight.now)}

    case sight.world |> Refinery.lots() |> Refinery.running() do
      [] -> pumps
      [lot] -> pumps ++ [{:refines, lot}]
      [lot | more] -> pumps ++ [{:refines, lot}, {:refining, length(more)}]
    end
  end

  # ---- Skiffs ----
  # A connected pump needs no flight. While flight is held it belongs to `carries_on/1`.

  defp skiff(%{activity: %{phase: :on_route}} = s, ship, _) do
    case Skiff.next_action(s) do
      {act, order} when act in [:collect, :deliver] ->
        event =
          if act == :collect, do: {:collects, order.pickup}, else: {:delivers, order.destination}

        stop = s |> Post.destination() |> Tuple.to_list()

        %{
          moment(s, event, {:away, apart(ship.p, stop)})
          | parcel: order.payload_id,
            speed: speed(ship.v),
            rare: false
        }

      _ ->
        nil
    end
  end

  defp skiff(%{activity: %{phase: :approaching}} = s, ship, _) do
    bay = Skiff.berth(s)
    %{moment(s, {:docks, bay}, {:away, apart(ship.p, Chart.seat(bay))}) | speed: speed(ship.v)}
  end

  defp skiff(%{activity: %{phase: :fueling, due_at: due}} = s, %{live: true}, now)
       when is_integer(due),
       do: moment(s, {:fills, Skiff.berth(s)}, {:left, left(due, now)})

  defp skiff(%{activity: %{phase: :departing}} = s, _, _),
    do: moment(s, {:backs_out, Skiff.berth(s)}, :now)

  defp skiff(_, _, _), do: nil

  # Without Unreal the timetable moves every Skiff, so every deadline is known.
  defp scheduled(%{activity: %{due_at: due, phase: phase}} = s, now) when is_integer(due) do
    event =
      case phase do
        :on_route -> :calls
        :approaching -> {:docks, Skiff.berth(s)}
        :fueling -> {:fills, Skiff.berth(s)}
        :departing -> {:backs_out, Skiff.berth(s)}
      end

    %{moment(s, event, {:left, left(due, now)}) | rare: phase != :on_route}
  end

  defp scheduled(_, _), do: nil

  defp moment(s, event, measure) do
    %Moment{
      id: "skiff-#{s.id}",
      subject: {:skiff, s.id},
      event: event,
      measure: measure,
      kg: BerthRegister.required(s)
    }
  end

  # ---- Dredgers ----

  defp dredger(%{beam: %{step: step} = beam} = tug, _, _) do
    case step do
      "open" -> tug(tug, :unfurls, :now)
      "light" -> tug(tug, :leaves_beam, {:left, ceil(max(beam.window - beam.seconds, 0))})
      "coast" -> tug(tug, :leaves_loom, {:away, tug.distance})
      _ -> nil
    end
  end

  defp dredger(%{service: step} = tug, customers, now) when is_binary(step) do
    case Enum.find(customers, &(&1.id == :dredger)) do
      %{phase: :approaching} ->
        tug(tug, {:docks, 3}, {:away, apart(tug.position, @dock)})

      %{phase: :fueling, due_at: due} = c when tug.physics ->
        %{tug(tug, {:fills, 3}, {:left, left(due, now)}) | kg: Mass.to_kg(c.amount)}

      %{phase: :departing} ->
        tug(tug, {:backs_out, 3}, :now)

      _ ->
        nil
    end
  end

  defp dredger(%{phase: "approach"} = tug, _, _),
    do: tug(tug, :stops_at_stern, {:away, tug.remaining})

  defp dredger(%{phase: "holding"} = tug, _, _), do: tug(tug, :holds_at_stern, :now)
  defp dredger(%{phase: "inbound"} = tug, _, _), do: tug(tug, :nears_stern, {:away, tug.distance})
  defp dredger(%{phase: "cleared"} = tug, _, _), do: tug(tug, :lets_go, :now)
  defp dredger(%{phase: "drifting"} = tug, _, _), do: tug(tug, :ice_drifts, {:away, tug.distance})
  defp dredger(%{phase: "accepted"} = tug, _, _), do: tug(tug, :ice_taken, :now)
  defp dredger(_, _, _), do: nil

  defp tug(tug, event, measure),
    do: %Moment{
      id: "dredger",
      subject: :dredger,
      event: event,
      measure: measure,
      speed: tug.speed
    }

  defp gate(d),
    do: %Moment{
      id: d.visit,
      subject: {:inbound, d.visit},
      event: {:reaches_gate, d.slot + 1},
      measure: {:away, d.range},
      speed: d.speed
    }

  # ---- Ring Eight ----
  # The foreman reports which crews are at a joint, but no distance that means the same at every stage.

  defp ring(%{crews: crews}, held) when map_size(crews) > 0 do
    joining =
      crews
      |> Map.values()
      |> Enum.filter(&Map.get(&1, :joining, false))
      |> Enum.sort_by(& &1.bay)

    cond do
      held ->
        oldest = crews |> Map.values() |> Enum.min_by(& &1.bay)

        [
          %Moment{
            id: "ring",
            subject: :ring,
            event: {:resumes, map_size(crews), oldest},
            measure: :later
          }
        ]

      joining != [] ->
        [
          %Moment{
            id: "ring",
            subject: :ring,
            event: {:joins, hd(joining), length(joining)},
            measure: :now
          }
        ]

      true ->
        []
    end
  end

  defp ring(_, _), do: []

  defp crossing(%{traffic: %{jobs: jobs, crossing: holder}}) do
    case for(%{stage: :waiting} = j <- jobs, do: j.serial) do
      [] -> []
      serials -> [{:crossing, serials, holder}]
    end
  end

  defp crossing(_), do: []

  # ---- The queue at Argosy ----

  defp queue(sight) do
    sight.queue
    |> Enum.with_index()
    |> Enum.map(fn
      {c, 0} ->
        reason =
          case BerthRegister.clearance(sight.customers, c, sight.world.argosy.gauge.fuel_kg) do
            {:ok, _} -> :next
            {:error, reason} -> reason
          end

        {:queue, c, reason}

      {c, n} ->
        {:queue, c, {:behind, Enum.at(sight.queue, n - 1).id}}
    end)
  end

  # ---- Measures ----

  # Orders the list and nothing else. A slow ship is taken to cover a metre a second.
  defp soon(%{measure: :now}), do: 0
  defp soon(%{measure: {:left, s}}), do: s
  defp soon(%{measure: {:away, m}, speed: v}), do: m / max(v, 1.0)
  defp soon(%{measure: :later}), do: :later

  defp left(due, now), do: max(due - now, 0)
  defp speed(nil), do: 0.0
  defp speed(v), do: v |> Enum.map(&(&1 * &1)) |> Enum.sum() |> :math.sqrt()
  defp apart(a, b), do: a |> Enum.zip_with(b, &-/2) |> speed()
end
