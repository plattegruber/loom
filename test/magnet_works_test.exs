defmodule Loom.MagnetWorksTest do
  use ExUnit.Case, async: true
  import Phoenix.LiveViewTest
  alias Loom.{Flight, RingLine, RingProduction}

  defp observe(line, t, row, owner) do
    id = RingLine.id()

    status = %{
      at: t * 1000,
      owners: %{id => owner},
      entities: %{
        id => %{
          "fields" => %{"order" => RingProduction.order(line), "progress" => "F2|D,6;D,2;" <> row}
        }
      }
    }

    RingProduction.observe(line, status)
  end

  defp step(line, t, row), do: elem(observe(line, t, row, :physics), 0)

  defp start do
    line = %{first: 12, runs: %{}, steps: Map.new(12..36, &{&1, -1}), receipts: %{}, held: %{}}
    step(line, 0, "W,0,0,0,0")
  end

  @tag :tmp_dir
  test "the readback leases one lane, the saddle, magnet and pins have separate receipts", %{
    tmp_dir: dir
  } do
    l = start()
    # Two already supported pitches, one trailing saddle to finish.
    l = %{l | steps: l.steps |> Map.put(18, 4) |> Map.put(19, 4)} |> step(1, "")
    assert l.runs[4] == {18, 4}
    l = step(l, 2, "+4,18,4,9,750,90,400")
    assert l.magnets.packs[18].source == :receipt
    assert l.runs[3] == nil
    # The foreman is still speaking to the truss beds.
    request = List.last(l.traffic.air.pending)
    assert request.kind == :magnet_request
    assert request.start > 2
    l = step(l, request.finish, "+4,18,4,14,0,0,1050")
    assert l.magnets.packs[18].stage == :magnet_offer
    l = step(l, request.finish + 1, "+4,19,4,9,750,90,400")
    assert l.runs[3] == nil
    path = Path.join(dir, "book")
    Flight.save(path, l)
    assert Flight.load(path) == l
    {l, view} = observe(l, 100, "+3,18,5,9,0,0,800", :host)
    assert l.runs[3] == nil
    assert view.magnets.waiting == [43]
    {l, view} = observe(l, 101, "+3,18,5,9,0,0,800", :physics)
    assert l.runs[3] == {18, 5}
    assert l.receipts[{18, 5}] == nil
    assert Enum.count(l.traffic.air.history, &(&1.ref == 42)) == 3
    html = render_component(&LoomWeb.RingPanel.front/1, line: view, bay: 18, ring: nil)
    assert html =~ "Magnet M8-42"
    assert html =~ "Saddles ready at 43"
    assert l == step(l, 102, "+3,19,5,9,0,0,999")
    assert l == step(l, 103, "+3,18,5,9,1501,0,999")
    l = step(l, 104, "+3,18,5,9,911,0,999")
    assert l.magnets.packs[18].seated_at == 104
    assert l.magnets.awaiting == [18]
    assert l.magnets.packs[18].secured_at == nil
    assert l.runs[21] == {18, 6}
    l = step(l, 105, "+3,18,5,14,0,0,1333")
    assert l.magnets.packs[18].home_at == 105
    l = step(l, 106, "+21,18,6,9,0,0,0")
    assert l.magnets.packs[18].secured_at == 106
    assert l.magnets.awaiting == []
    assert l.magnets.active == 19
    assert l.runs[3] == nil
    assert step(l, 126, "").runs[3] == {19, 5}
  end

  test "a carrier inherited in flight keeps its order, no invented radio calls or saddle receipt" do
    l = Map.delete(start(), :magnets)
    l = %{l | steps: Map.put(l.steps, 18, 5), runs: Map.put(l.runs, 3, {18, 5})}
    updated = step(l, 1, "+3,18,5,4,210000,0,24")
    assert updated.traffic.air == l.traffic.air
    assert updated.magnets.packs[18].source == :inherited
    assert updated.runs[3] == {18, 5}
    assert updated.receipts == %{}
    updated = step(updated, 2, "+3,18,5,9,0,0,999")
    updated = step(updated, 3, "+21,18,6,9,0,0,0")
    assert updated.magnets.packs[18].secured_at == 3
    assert updated.magnets.packs[18].home_at == nil
    assert step(updated, 4, "+3,18,5,14,0,0,1111").magnets.packs[18].home_at == 4
  end
end
