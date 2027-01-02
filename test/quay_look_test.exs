defmodule LoomWeb.QuayLookTest do
  use ExUnit.Case, async: true
  import Phoenix.LiveViewTest, only: [render_component: 2]
  alias Loom.Radio.Transmission
  alias LoomWeb.Instruments

  @now 1_000

  test "the signal is live only while a call is on air, and names the speaker" do
    speaking = comms(%{pending: [call(@now - 1)]})
    assert speaking =~ ~r/<loom-signal[^>]* label="Skiff 03" live/
    refute comms(%{pending: [call(@now + 5)]}) =~ ~r/<loom-signal[^>]* live/
    refute comms(%{pending: []}) =~ ~r/<loom-signal[^>]* live/
  end

  test "a paused receiver says so and does not show a call it is not following" do
    paused = comms(%{pending: [call(@now - 1)], paused: true})
    assert paused =~ ~s(label="Paused")
    refute paused =~ ~r/<loom-signal[^>]* live/
  end

  test "each inbound Dredger keeps its place and says whether its flight is held" do
    html =
      render_component(&Instruments.approaches/1,
        flight: 15,
        note: nil,
        incoming: [
          dredger("D07-3", physics: false),
          dredger("D07-4", ready: true),
          dredger("D07-5", [])
        ]
      )

    assert [_, held, waiting, flying] = String.split(html, "<tr")
    assert held =~ "1 · D07-3" and held =~ "Flight held"
    assert waiting =~ "2 · D07-4" and waiting =~ "Waiting for stern"
    assert flying =~ "3 · D07-5" and flying =~ "1.25 km to gate · 40 m/s"
  end

  test "a hangar without a due time shows no countdown" do
    timed = register(%{due_at: @now + 20, phase: :fueling})
    assert timed =~ ~r/<loom-orbit[^>]* value="20"/
    untimed = register(%{due_at: nil, phase: :approaching})
    refute untimed =~ "loom-orbit"
    assert untimed =~ "Flight"
  end

  test "a still shows its picture and no stray words" do
    html =
      render_component(&Instruments.viewer/1,
        stills: [{"quay", "Quay"}],
        frame: 0,
        finished: false,
        inner_block: []
      )

    assert html =~ "/art/quay.webp"
    refute html =~ ~r/>\s*false\s*</
  end

  defp comms(given) do
    render_component(&Instruments.comms/1,
      messages: [],
      air: %{pending: given.pending},
      now: @now,
      paused: Map.get(given, :paused, false),
      selected: nil,
      skiffs: []
    )
  end

  defp call(start) do
    %Transmission{
      seq: 1,
      kind: :request,
      ship: 3,
      lane: nil,
      start: start,
      finish: start + 4,
      listeners: [0]
    }
  end

  defp dredger(visit, changes) do
    Map.merge(
      %{
        visit: visit,
        slot: 0,
        gate: [0, 12_000, 0],
        ice: "45,000 kg",
        physics: true,
        ready: false,
        range: 1_250.0,
        speed: 40.0
      },
      Map.new(changes)
    )
  end

  defp register(ship) do
    render_component(&Instruments.register/1, lanes: %{1 => Map.put(ship, :id, 3)}, now: @now)
  end
end
