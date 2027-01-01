defmodule Loom.Beam do
  @moduledoc """
  One optical booking on the fixed Argosy. Unreal checkpoints the physical
  exposure with the velocity. No wall-clock catch-up is valid for thrust.
  """
  alias Loom.{Return, Service, Watch}
  @bank "Equator"
  @window 300
  @power 3000
  @limit @power * @window
  @labels %{
    "cross" => "Clearing the gallery",
    "run" => "Outbound burn",
    "open" => "Turning and unfurling",
    "light" => "Beam window",
    "coast" => "Coasting under sail",
    "handoff" => "Returning authority"
  }
  def labels, do: @labels

  def telemetry(parts, raw) when length(parts) >= 14 do
    [step, delay, window, power] = Enum.drop(parts, 10)

    [sail, seconds, energy, impulse, locked, watts] =
      String.split(raw, ",")
      |> Enum.map(fn s ->
        {n, ""} = Float.parse(s)
        n
      end)

    %{
      step: step,
      delay: String.to_integer(delay),
      window: String.to_integer(window),
      limit: String.to_integer(power),
      sail: sail,
      seconds: seconds,
      energy: energy,
      impulse: impulse,
      locked: locked == 1,
      power: watts,
      label: Map.fetch!(@labels, step)
    }
  end

  def telemetry(_, _), do: nil

  def suffix(w) do
    e = w.expedition

    if Map.has_key?(@labels, e["step"]),
      do: Enum.join(["", e["step"], e["delay"], e["window"], e["power"]], "/"),
      else: ""
  end

  def publish(state, w) do
    t = Return.survey(state)
    key = Return.key(state.entities)
    owner = state.owners[key]

    if (t && t.service == "ready") || w.expedition["step"] in ["away", "admitting"] do
      observation =
        case {t, w.expedition["step"], Loom.Inbound.list(state)} do
          {nil, "away", [%{ready: true, physics: true} = lead | _]} ->
            {:gate, lead.visit, lead.bp}

          _ ->
            t
        end

      updated = GenServer.call(Watch, {:beam, observation, owner})

      case updated.expedition["step"] do
        "away" when owner == :host -> ActorSync.delete(Loom.Sync, key)
        "admitting" when is_nil(t) -> Return.admit(Loom.Sync)
        _ -> :ok
      end

      updated
    else
      w
    end
  end

  defp stage(w, e, step, now, text) do
    %{w | expedition: Map.put(e, "step", step), at: max(w.at, now)}
    |> Loom.Universe.transmit(nil, "Argosy", text)
  end

  defp v2(a), do: Enum.sum(Enum.map(a, &(&1 * &1)))

  # A reservation is committed before changing the incoming body's directive.
  def observe(%{expedition: %{"step" => "away"} = e} = w, {:gate, id, bp}, nil, now)
      when bp in 1000..2000 do
    slot = %{"visit" => id, "entry_bp" => bp, "closed" => true, "stopped" => false}

    stage(
      put_in(w.argosy.stern, slot),
      Map.take(e, ~w(seed closed last spent)),
      "admitting",
      now,
      "#{id} at the holding gate. Stern reserved."
    )
  end

  def observe(w, {:gate, _, _}, _, _), do: w

  def observe(w, nil, _, _), do: reset_exit(w)

  def observe(w, t, owner, now) do
    e = w.expedition
    phase = e["step"]
    b = t.beam
    [x, y, z] = t.position
    [u, v, h] = t.velocity

    clear =
      w.argosy.stern && w.argosy.stern["visit"] == t.visit && w.argosy.stern["reserved"] == false &&
        t.accepted && w.argosy.raw_ice[t.ice.id] != nil && t.service == "ready" &&
        match?(%{"step" => "ready", "remaining" => 0}, Service.get(w))

    active = owner == :physics and abs(t.at - now * 1000) < 2200
    exit_ok = y <= -64000 and v < -5 and abs(u) < 0.5 and abs(h) < 0.5

    cond do
      !clear or phase == "away" ->
        w

      phase in [nil, "admitting"] and active and t.speed < 0.05 and
          v2([x - 75, y - 340, z - 55]) < 0.25 ->
        plan =
          Map.merge(e, %{
            "bank" => @bank,
            "visit" => t.visit,
            "power" => @power,
            "window" => @window,
            "delay" => 0,
            "fuel_in" => t.fuel,
            "start" => now,
            "seed" => e["seed"] || :erlang.phash2({t.visit, t.at}),
            "closed" => e["closed"] || 0
          })

        stage(
          w,
          plan,
          "cross",
          now,
          "07, equatorial optics reserved. Move beyond the rim with sail folded."
        )

      is_nil(b) or b.step != phase or t.visit != e["visit"] ->
        w

      phase == "handoff" and owner == :host and exit_ok ->
        close(w, t, now)

      !active ->
        reset_exit(w)

      phase == "cross" and t.speed < 0.04 and v2([x - 335, y - 340, z - 135]) < 0.25 ->
        stage(w, e, "run", now, "Rim clear. Accelerate along the outer lane.")

      phase == "run" and y < -4100 and v < -15 and abs(x - 335) < 5 and abs(z - 135) < 5 ->
        stage(w, e, "open", now, "Deployment volume clear. Turn the sail toward Argosy.")

      phase == "open" and b.locked and b.sail >= 0.99999 and
        abs(Enum.at(t.q, 0) + Enum.at(t.q, 3)) > 1.41421 and y < -4500 and abs(x - 335) < 20 and
        abs(z - 135) < 20 and v < -5 ->
        stage(w, e, "light", now, "07 aligned. Enable the booked window. Blank on loss of lock.")

      phase == "light" and b.seconds >= e["window"] - 0.0001 and valid?(b, e) ->
        stage(
          w,
          Map.put(e, "ended", now),
          "coast",
          now,
          "Window closed. Coast to the outer boundary."
        )

      phase == "coast" and exit_ok and valid?(b, e) and b.power == 0 and now - e["ended"] >= 10 ->
        since = if e["seen_at"] && (t.at - e["seen_at"]) in 0..2000, do: e["exit_at"], else: t.at

        if t.at - since >= 8000 do
          stage(
            w,
            Map.drop(e, ~w(exit_at seen_at)),
            "handoff",
            now,
            "07 outbound. Return the physics grant."
          )
        else
          %{w | expedition: Map.merge(e, %{"exit_at" => since, "seen_at" => t.at})}
        end

      phase == "coast" ->
        reset_exit(w)

      true ->
        w
    end
  end

  defp reset_exit(w), do: %{w | expedition: Map.drop(w.expedition, ~w(exit_at seen_at))}

  defp valid?(b, e),
    do:
      b.energy >= 0 and b.energy <= min(@limit, e["power"] * e["window"]) + 0.01 and
        b.impulse >= 0 and b.impulse <= 2 * b.energy * 1.0e9 / 299_792_458 + 1

  defp close(w, t, now) do
    e = w.expedition
    b = t.beam

    if valid?(b, e) and b.power == 0 and b.seconds >= e["window"] - 0.0001 do
      last = %{
        "visit" => t.visit,
        "fuel" => t.fuel,
        "burn" => e["fuel_in"] - t.fuel,
        "mass" => t.mass,
        "ice" => t.ice.id,
        "raw_kg" => t.ice.mass_kg,
        "energy_gj" => b.energy,
        "impulse_ns" => b.impulse,
        "at" => now,
        "speed" => t.speed,
        "elapsed" => now - e["start"],
        "position" => t.position
      }

      after_trip = %{
        "seed" => e["seed"],
        "last" => last,
        "spent" => (e["spent"] || 0) + b.energy,
        "closed" => e["closed"] + 1
      }

      stage(
        w,
        after_trip,
        "away",
        now,
        "#{t.visit} off watch. Beam released. Argosy retains the catch receipt."
      )
    else
      w
    end
  end

  # Analytical fuel-balance script only. The live pool draws while the stern is busy too.
  def return_gap(seed, visit) do
    draw = (1 + :erlang.phash2({seed, visit}, 999_999)) / 1_000_000
    max(60, round(-:math.log(draw) * 5 * 365.25 * 86400 / 20000))
  end
end
