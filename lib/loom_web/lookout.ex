defmodule LoomWeb.Lookout do
  @moduledoc """
  Watch, the Director's second screen beside Unreal. It names the next thing worth seeing
  and the key that frames it. `Loom.Lookout` decides what is listed. This module only words it.
  """
  use Phoenix.Component
  alias Loom.Lookout
  alias Loom.Lookout.Moment

  embed_templates "lookout/*"

  @rows 6

  @doc "Everything the page shows, from one observation. `picked` is the id the Director chose to stay with."
  @spec view(map(), String.t() | nil) :: map()
  def view(sight, picked) do
    moments = Lookout.upcoming(sight)
    chosen = Enum.find(moments, &(&1.id == picked))
    lead = chosen || if sight.flight != 0, do: Lookout.lead(moments)

    %{
      lead: lead,
      first: List.first(moments),
      picked: chosen && chosen.id,
      rows: rows(moments, chosen),
      held_up: Lookout.held_up(sight),
      carries_on: Lookout.carries_on(sight),
      far: far(sight)
    }
  end

  @doc "The Skiff the hologram marks, if the page is about one."
  @spec hull(map()) :: pos_integer() | nil
  def hull(%{lead: lead, first: first}) do
    case lead || first do
      %{subject: {:skiff, id}} -> id
      _ -> nil
    end
  end

  # Routine mail fills the list. It never pushes out anything rarer, or the one being watched.
  defp rows(moments, chosen) do
    {kept, mail} = Enum.split_with(moments, &(&1.rare or &1 == chosen))
    shown = Enum.take(kept, @rows) ++ Enum.take(mail, max(@rows - length(kept), 0))
    Enum.filter(moments, &(&1 in shown))
  end

  # Dredgers fly far outside the picture. It marks their direction at its edge.
  defp far(sight) do
    tug =
      if sight.tug, do: [%{id: "dredger", name: "Dredger 07", p: sight.tug.position}], else: []

    case Enum.sort_by(sight.incoming, & &1.range) do
      [] ->
        tug

      [one] ->
        tug ++ [%{id: "inbound", name: one.visit, p: one.position}]

      [near | _] = all ->
        tug ++ [%{id: "inbound", name: "#{length(all)} Dredgers", p: near.position}]
    end
  end

  @doc "What is about to happen, as a sentence without its full stop."
  @spec title(Moment.t()) :: String.t()
  def title(%{event: {:resumes, _, _}}), do: "Ring Eight goes back to work"
  def title(%{event: {:joins, crew, 1}}), do: "A crew is joining bay #{bay(crew)}"
  def title(%{event: {:joins, _, n}}), do: "#{n} crews are at a joint on Ring Eight"
  def title(%{event: event} = m), do: "#{who(m.subject)} #{does(event)}"

  defp does({:collects, stop}), do: "collects at #{stop}"
  defp does({:delivers, stop}), do: "delivers to #{stop}"
  defp does({:docks, bay}), do: "docks at #{hangar(bay)}"
  defp does({:fills, bay}), do: "finishes fueling at #{hangar(bay)}"
  defp does({:backs_out, bay}), do: "backs out of #{hangar(bay)}"
  defp does({:reaches_gate, n}), do: "reaches gate #{n}"
  defp does(:calls), do: "calls for fuel"
  defp does(:unfurls), do: "unfurls its sail"
  defp does(:leaves_beam), do: "leaves the beam"
  defp does(:leaves_loom), do: "crosses the outer boundary"
  defp does(:stops_at_stern), do: "stops short of the stern"
  defp does(:holds_at_stern), do: "holds at the stern"
  defp does(:nears_stern), do: "makes its final approach"
  defp does(:lets_go), do: "lets go of its ice"
  defp does(:ice_drifts), do: "has let its ice drift in"
  defp does(:ice_taken), do: "has handed over its ice"

  @doc "One more fact, or an empty string."
  @spec detail(Moment.t()) :: String.t()
  def detail(%{parcel: id}) when is_binary(id), do: "Parcel #{id}"

  def detail(%{event: {:docks, _}, kg: kg}) when is_number(kg),
    do: "Needs #{kilos(kg)} kg of fuel"

  def detail(%{event: {:fills, _}, subject: :dredger, kg: kg}),
    do: "#{kilos(kg)} kg to go at #{Loom.Service.rate()} kg/s"

  def detail(%{event: {:fills, _}, kg: kg}),
    do: "#{kilos(kg)} kg to go at #{Loom.Propellant.rate()} kg/s"

  def detail(%{event: {:backs_out, _}, subject: {:skiff, _}}),
    do: "Full, and back to its mail run"

  def detail(%{event: :unfurls}), do: "Turning toward Argosy"
  def detail(%{event: :leaves_beam}), do: "Its last push. After that it coasts"
  def detail(%{event: :stops_at_stern}), do: "Carrying ice for the refinery"
  def detail(%{event: :nears_stern}), do: "Carrying ice for the refinery"
  def detail(%{event: {:reaches_gate, _}}), do: "Carrying ice for the refinery"
  def detail(%{event: {:joins, crew, 1}}), do: "#{crew.name} · at Ashgrove"

  def detail(%{event: {:joins, crew, _}}), do: "#{crew.name} · bay #{bay(crew)} · at Ashgrove"

  def detail(%{event: {:resumes, n, crew}}),
    do: "#{n} crews. Bay #{bay(crew)} is on #{downcase(crew.name)} · at Ashgrove"

  def detail(_), do: ""

  @doc "The time left or the distance to go, and what that number means. Held flight has no now."
  @spec measure(Moment.t(), non_neg_integer() | nil) :: {String.t(), String.t()}
  def measure(%{measure: :now}, 0), do: {"At once", "when flight resumes"}
  def measure(%{measure: :now}, _), do: {"Now", "under way"}
  def measure(%{measure: :later}, _), do: {"", ""}
  def measure(%{measure: {:left, s}}, _), do: {span(s), "left"}
  def measure(%{measure: {:away, m}}, _), do: {distance(m), "away"}

  # Keys as the unified Unreal window defines them. Tab changes site, and each site has its own.
  @doc "The Unreal key that frames this moment, and the site it works at."
  @spec key(Moment.t()) :: {String.t(), String.t()}
  def key(%{subject: {:skiff, id}}), do: {to_string(id), "Argosy"}
  def key(%{subject: :ring}), do: {"6", "Ashgrove"}
  def key(_), do: {"R", "Argosy"}

  @doc "Where Mission Control says more about this."
  @spec page(Moment.t()) :: {String.t(), String.t()}
  def page(%{subject: {:skiff, id}}), do: {"/map/#{id}", "Open on the map"}

  def page(%{subject: :ring, event: {:joins, crew, _}}),
    do: {"/ashgrove?bay=#{crew.bay + 24}", "Open bay #{bay(crew)}"}

  def page(%{subject: :ring}), do: {"/ashgrove", "Open Ashgrove"}
  def page(_), do: {"/returns", "Open Returns"}

  @doc "One line of what is held up: who, why, and where to read more."
  @spec trouble(tuple(), integer()) :: {String.t(), String.t(), String.t()}
  def trouble({:queue, c, reason}, now) do
    since = if c.requested_at, do: " Waiting #{span(max(now - c.requested_at, 0))}.", else: ""
    {"#{customer(c.id)} waits for a hangar", because(reason) <> since, "/"}
  end

  def trouble({:slow, id, %{stop: stop, seconds: s, usual: {least, most}}}, _) do
    {"#{who({:skiff, id})} is still on its way to #{stop}",
     "#{div(s, 60)} min of flight. Recent ones took #{div(least, 60)} to #{div(most, 60)}.",
     "/map/#{id}"}
  end

  def trouble({:not_flying, [id]}, _),
    do: {"#{who({:skiff, id})} is not moving", "Unreal is not flying it.", "/map/#{id}"}

  def trouble({:not_flying, [id | _] = ids}, _),
    do:
      {"#{length(ids)} Skiffs are not moving",
       "Unreal is not flying #{Enum.map_join(ids, ", ", &pad/1)}.", "/map/#{id}"}

  def trouble({:stern, visits, holder}, _) do
    {"#{Enum.join(visits, ", ")} #{if length(visits) == 1, do: "waits", else: "wait"} for the stern",
     if(holder,
       do: "Reserved for #{holder} until it leaves.",
       else: "Argosy has not reserved it yet."
     ), "/returns"}
  end

  def trouble({:crossing, serials, holder}, _) do
    {"Truss #{Enum.join(serials, ", ")} #{if length(serials) == 1, do: "waits", else: "wait"} at 7A",
     if(holder, do: "Truss #{holder} has the crossing.", else: "The truss ahead goes first."),
     "/ashgrove"}
  end

  def trouble({:fills, id, bay, s}, _),
    do: {"#{customer(id)} is fueling at #{hangar(bay)}", "Full in #{span(s)}.", "/"}

  def trouble({:refines, lot}, now) do
    kg = lot["yield_g"] && " About #{kilos(round(lot["yield_g"] / 1000))} kg."
    {"#{lot["id"]} becomes fuel", "#{moment_at(lot["finish_at"], now)}.#{kg}", "/refinery"}
  end

  def trouble({:refining, 1}, _), do: {"1 more lot is refining", "", "/refinery"}
  def trouble({:refining, n}, _), do: {"#{n} more lots are refining", "", "/refinery"}

  defp because(:next), do: "Argosy is about to assign one."
  defp because(:occupied), do: "Every hangar it can use is taken."
  defp because(:insufficient_fuel), do: "Argosy cannot promise enough fuel."
  defp because({:behind, id}), do: "Behind #{customer(id)}."

  @doc "The sender, under the name every page uses."
  @spec voice(map()) :: String.t()
  def voice(%{from: "Watch"}), do: "Argosy watch"
  def voice(%{from: from}), do: from

  @doc "When flight stopped, in words. Loom knows it only for a flight this watch has seen."
  @spec stopped(Loom.Universe.t(), integer()) :: {String.t(), String.t()}
  def stopped(%{flight: {:held, at}}, now),
    do: {"Nothing has moved since #{instant(at, now)}", ""}

  def stopped(%{radio: [last | _]}, now),
    do: {"Nothing is moving", "The last radio call was at #{instant(last.at, now)}. "}

  def stopped(_, _), do: {"Nothing is moving", ""}

  defp moment_at(at, now) do
    # Lowercase inside a sentence, and it starts one here.
    case Date.diff(
           DateTime.to_date(DateTime.from_unix!(at)),
           DateTime.to_date(DateTime.from_unix!(now))
         ) do
      0 -> "Today at #{clock(at)}"
      1 -> "Tomorrow at #{clock(at)}"
      _ -> Calendar.strftime(DateTime.from_unix!(at), "%-d %b at ") <> clock(at)
    end
  end

  defp instant(at, now) do
    day =
      Date.diff(
        DateTime.to_date(DateTime.from_unix!(now)),
        DateTime.to_date(DateTime.from_unix!(at))
      )

    if day == 0,
      do: clock(at),
      else: clock(at) <> Calendar.strftime(DateTime.from_unix!(at), " on %-d %b")
  end

  defp clock(at), do: Calendar.strftime(DateTime.from_unix!(at), "%H:%M UTC")

  defp span(s) when s < 60, do: "#{s} s"
  defp span(s) when s < 3600, do: "#{div(s, 60)}:#{pad(rem(s, 60))}"
  defp span(s), do: "#{div(s, 3600)} h #{rem(div(s, 60), 60)} min"

  defp distance(m) when m < 1000, do: "#{ceil(m)} m"
  defp distance(m), do: "#{:erlang.float_to_binary(m / 1000, decimals: 1)} km"

  defp kilos(kg), do: Regex.replace(~r/\B(?=(\d{3})+(?!\d))/, to_string(round(kg)), ",")
  defp who({:skiff, id}), do: "Skiff #{pad(id)}"
  defp who({:inbound, visit}), do: visit
  defp who(:dredger), do: "Dredger 07"
  defp customer(:dredger), do: "Dredger 07"
  defp customer("tanker-" <> _ = id), do: Loom.TankerClearance.name(id)
  defp customer(id) when is_binary(id), do: Loom.Maintenance.name(id)
  defp customer(id) when id > 8000, do: "DT-01 #{id}"
  defp customer(id), do: who({:skiff, id})
  defp hangar(bay), do: "H#{pad(bay)}"
  defp bay(crew), do: pad(crew.bay + 24)
  defp pad(n), do: String.pad_leading(to_string(n), 2, "0")
  defp downcase(<<first::utf8, rest::binary>>), do: String.downcase(<<first::utf8>>) <> rest
end
