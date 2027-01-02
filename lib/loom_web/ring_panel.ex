defmodule LoomWeb.RingPanel do
  @moduledoc "Read-only presentation of one Ring Eight commission and its independent film review."
  use Phoenix.Component
  import LoomWeb.Instruments, only: [utc: 1]

  defp fuel_report(nil), do: nil

  defp fuel_report(world) do
    active = world.relief && world.relief.active
    roster = world.rim_drones
    returning = roster[active]
    home = for {id, d} <- roster, d.state == :seeking and id != active, do: id
    at_arm = if returning && returning.state in [:fueling, :departing], do: 1, else: 0

    study = Loom.Argosy.tender_study(world)

    packs =
      for id <- 8171..8178,
          d = roster[id],
          do: {id, Loom.Mass.to_grams(Loom.Vehicle.fuel(d.vehicle)) / 1000}

    net = if world.fuel_net, do: Loom.FuelNet.report(world.fuel_net, world.at)
    mobile = Loom.MobileService.mobile?(world, active)
    station = if mobile, do: Loom.FuelNet.name(net.choice), else: "H02"

    status =
      if returning do
        case returning.state do
          :seeking ->
            if Loom.MobileService.quoting?(world, active),
              do: "On the radio at Old Town",
              else: "Flying to Argosy"

          :calling ->
            "At the holding point"

          :approaching ->
            "Approaching #{station}"

          :fueling ->
            "Taking fuel at #{station}"

          :departing ->
            "Clearing #{station}"

          :returning ->
            "Returning to Old Town"

          _ ->
            "Awaiting pilot"
        end
      end

    %{
      active: active,
      status: status,
      home: length(home),
      away_crew: if(active, do: Enum.count(home, &(div(&1, 10) == div(active, 10))), else: 0),
      pack_waiting: Enum.count(home, &(&1 in 8171..8178)),
      at_arm: if(mobile, do: 0, else: at_arm),
      net: net,
      tankers:
        for(
          {id, s} <- Enum.sort(world.tankers),
          do: %{
            name: Loom.FuelNet.name(id),
            kg: Loom.Mass.to_kg(s.cargo.remaining),
            status:
              cond do
                s.mode == :approaching ->
                  "Docking at H01"

                s.mode == :loading ->
                  "Loading at H01"

                s.mode == :departing ->
                  "Clearing H01"

                s.mode == :outbound ->
                  "Returning to Old Town"

                s.leg == 4 ->
                  "Holding outside H01"

                s.mode == :returning ->
                  "Inbound to Argosy"

                mobile and net.choice == id and returning.state != :returning ->
                  "Serving #{active}"

                true ->
                  "On station"
              end
          }
        ),
      quotes: [{"Next duty", study.next_duty}, {"Fill to capacity", study.full}],
      study: study,
      packs: packs
    }
  end

  @legs %{
    "0" => "Lifting clear",
    "1" => "Crossing to Ring Eight",
    "2" => "Lowering into line",
    "3" => "Inserting the truss",
    "4" => "Seating the pins",
    "5" => "Transferring the load",
    "6" => "Withdrawing",
    "7" => "Installation complete",
    "9" => "Verifying locks"
  }

  @doc "The whole site in a few words, for pages that only link here."
  @spec work(map() | nil) :: String.t()
  def work(%{line: %{crews: crews, online: online}}) when map_size(crews) > 0 do
    count = if map_size(crews) == 1, do: "1 crew", else: "#{map_size(crews)} crews"
    if online, do: "#{count} at work", else: "Work on hold · #{count}"
  end

  def work(ring), do: label(ring)

  @spec label(map() | nil) :: String.t()
  def label(nil), do: "Watch unavailable"

  def label(%{stage: "7", withdrawal_m: xs, installed: %{1 => _}}) when is_list(xs),
    do: @legs["7"]

  def label(%{owner: :host, order: "waiting", pending: nil, log: []}), do: "Waiting for Unreal"
  def label(%{owner: :host}), do: "Flight on hold"
  def label(%{order: "waiting", pending: nil, log: [_ | _]}), do: "Awaiting crew"
  def label(%{order: "waiting"}), do: "On the radio"
  def label(%{stage: "8", locked: n}), do: "#{n} of 8 locked"
  def label(%{stage: "7"}), do: "Checking clearance"
  def label(r), do: Map.get(@legs, r.stage, "Checking telemetry")

  defp why(nil), do: "The Ring Eight watch has no current sample."

  defp why(%{stage: "7", withdrawal_m: xs, installed: %{1 => _}}) when is_list(xs),
    do: "Socket 01 holds B1-0002. All eight drones have cleared the joint."

  defp why(%{owner: :host, order: "waiting", pending: nil, log: []}),
    do: "Open Fly-Loom.cmd on the Unreal workstation to bring the crew on watch."

  defp why(%{owner: :host}),
    do:
      "Unreal has no flight authority. Motion will resume from the saved checkpoint when it reconnects."

  defp why(%{pending: %{kind: :request}}),
    do: "The foreman is calling for a truss. The crew can respond once the call ends."

  defp why(%{pending: %{kind: :offer}}),
    do: "Crew 1 has eight available drones. The foreman is listening to their offer."

  defp why(%{pending: %{kind: :grant}}),
    do: "The foreman has reserved the job for Crew 1. The crew must confirm."

  defp why(%{pending: %{kind: :readback}}),
    do: "The crew is reading back the order. The drones wait for the end of the call."

  defp why(%{order: "waiting"}), do: "The rack is holding B1-0002 until a crew confirms the job."

  defp why(%{stage: "8"}),
    do: "The rack holds B1-0002 until all eight shoes lock. Only the small jets can fire."

  defp why(%{stage: "9"}),
    do: "Loom checks the eight pad records and saves custody before enabling the main engines."

  defp why(%{stage: s}) when s in ["0", "1", "2"],
    do: "The truss pilot controls eight main engines. The small jets stay off until release."

  defp why(%{stage: "3"}),
    do: "The pilot is braking and aligning the incoming eye with the receiving fork."

  defp why(%{stage: "4"}), do: "The receiving pins are closing. The crew still carries the load."

  defp why(%{stage: "5", installed: %{1 => _}}),
    do: "Installation confirmed. The shoes are releasing before the drones back away."

  defp why(%{stage: "5"}),
    do: "The pins are seated. The crew needs a confirmed installation receipt to unlock."

  defp why(%{stage: "6"}),
    do: "Each drone must brake to a stop 12 metres from its pad before the crew is free."

  defp why(_), do: "Waiting for valid telemetry."

  defp number(n), do: String.pad_leading(to_string(n), 2, "0")
  defp goal(n), do: Enum.find([0, 2, 5, 7, 9, 12, 14, 17, 25, 32, 39, 46], &(&1 > n))
  defp decimal(n, d), do: :erlang.float_to_binary(n / 1, decimals: d)
  defp kg(g), do: decimal(g / 1000, 2) <> " kg"
  defp distance(m) when m < 0.1, do: decimal(m * 1000, 1) <> " mm"
  defp distance(m), do: decimal(m, 2) <> " m"
  defp caller(%{from: 0}), do: "Foreman"
  defp caller(_), do: "Crew 1"

  defp words(tx, at) do
    all = String.split(tx.words)
    n = div(length(all) * max(0, at - tx.start), tx.finish - tx.start)
    Enum.join(Enum.take(all, n), " ") <> "…"
  end

  defp pad(nil, _), do: {"Unknown", "—", 0}

  defp pad(%{stage: s, pads: pads}, i) when s in ["8", "9"] do
    case Enum.at(pads, i) do
      [^i, p, ms, x, y, z, _, _, _]
      when p in 0..3 and is_integer(ms) and is_integer(x) and is_integer(y) and is_integer(z) ->
        gap = distance(:math.sqrt(x * x + y * y + z * z) / 1_000_000)

        case p do
          0 ->
            {"Inbound", gap, 0}

          1 ->
            {"Aligning", gap, 0}

          2 ->
            {if(ms < 2000, do: "Extending", else: "Latching"), decimal(ms / 1000, 1) <> " s",
             ms / 35}

          3 ->
            {"Locked", gap, 100}
        end

      _ when pads == [] ->
        {"Standby", "—", 0}

      _ ->
        {"Unknown", "—", 0}
    end
  end

  defp pad(%{stage: "7", withdrawal_m: xs}, i) when is_list(xs),
    do: {"Clear", distance(Enum.at(xs, i)), 100}

  defp pad(%{stage: "6"}, _), do: {"Backing off", "—", 0}
  defp pad(%{stage: "5", installed: %{1 => _}}, _), do: {"Releasing", "—", 0}
  defp pad(%{stage: s}, _) when s in ~w(0 1 2 3 4 5), do: {"Locked", "—", 100}
  defp pad(_, _), do: {"Unknown", "—", 0}

  defp progress(nil), do: -1
  defp progress(%{order: "waiting"}), do: 0
  defp progress(%{stage: s}) when s in ~w(8 9), do: 1
  defp progress(%{stage: s}) when s in ~w(0 1 2), do: 2
  defp progress(%{stage: s}) when s in ~w(3 4 5), do: 3
  defp progress(%{stage: s}) when s in ~w(6 7), do: 4
  defp progress(_), do: -1

  embed_templates "ring_panel/*"
end
