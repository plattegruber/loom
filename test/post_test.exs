defmodule Loom.PostTest do
  use ExUnit.Case
  alias Loom.{Flight, Post, Snapshot, Watch}
  @moduletag :tmp_dir
  defp one do
    w = Loom.Universe.new(10)

    %{
      w
      | radio: [],
        post_a: Map.take(w.post_a, ["P1-0001"]),
        skiffs: [
          %{hd(w.skiffs) | activity: %Loom.MailRun{}} |> Loom.Skiff.with_fuel(Loom.Mass.kg(200))
        ]
    }
  end

  test "only the assigned stopped hull at the correct end can transfer" do
    s = hd(one().skiffs)
    m = %{"p" => [-18, 343, 26], "v" => [0, 0, 0], "q" => [0, 0, 1, 0]}
    assert Post.contact?(s, "collected", m)
    refute Post.contact?(s, "delivered", m)
    refute Post.contact?(s, "collected", %{m | "v" => [0, 0.2, 0]})
    refute Post.contact?(s, "collected", %{m | "q" => [0, 0, 0, 1]})
    refute Post.contact?(%{s | id: 2}, "collected", m)

    refute Post.contact?(
             %{s | activity: Loom.Refueling.request(1) |> Loom.Refueling.reserve(1)},
             "collected",
             m
           )

    assert Post.contact?(
             %{
               s
               | current_delivery: %{s.current_delivery | picked_at: 3},
                 cargo: %Loom.CargoHold{payload: Post.parcel(one(), s)}
             },
             "delivered",
             %{
               m
               | "p" => [-164, 343, 26]
             }
           )
  end

  test "the same parcel survives a low-fuel diversion and restart, with one receipt", %{
    tmp_dir: dir
  } do
    path = Path.join(dir, "post.json")
    Snapshot.save!(path, one())
    opts = [physical: true, path: path, automatic: false, clock: fn -> 100 end]
    {:ok, p} = Watch.start_link(opts)
    current = fn pid -> hd(Watch.read(pid).skiffs) end
    pick = Flight.visit(current.(p))
    assert :hold == GenServer.call(p, {:flight, pick, "delivered"})
    assert :confirmed == GenServer.call(p, {:flight, pick, "collected"})
    assert :hold == GenServer.call(p, {:flight, pick, "collected"})
    assert Post.cargo_kg(current.(p)) == 96
    assert :ok == GenServer.call(p, {:test_low, 1})
    assert current.(p).activity.phase == :waiting
    GenServer.stop(p)
    {:ok, p} = Watch.start_link(Keyword.put(opts, :clock, fn -> 110 end))
    assert current.(p).activity.phase == :approaching
    assert :hold == GenServer.call(p, {:flight, Flight.visit(current.(p)), "delivered"})
    assert :confirmed == GenServer.call(p, {:flight, Flight.visit(current.(p)), "docked"})
    GenServer.stop(p)
    {:ok, p} = Watch.start_link(Keyword.put(opts, :clock, fn -> 1000 end))
    assert current.(p).activity.phase == :departing
    assert :confirmed == GenServer.call(p, {:flight, Flight.visit(current.(p)), "lane_clear"})
    assert Post.stop(current.(p)) == "B"
    assert current.(p).current_delivery.picked_at == 100
    assert Post.label(current.(p)) == "P1-0001"
    drop = Flight.visit(current.(p))
    assert :confirmed == GenServer.call(p, {:flight, drop, "delivered"})
    GenServer.stop(p)
    {:ok, p} = Watch.start_link(Keyword.put(opts, :clock, fn -> 2000 end))
    assert :hold == GenServer.call(p, {:flight, drop, "delivered"})
    assert :hold == GenServer.call(p, {:flight, pick, "collected"})
    assert current.(p).deliveries == 1
    assert Post.label(current.(p)) == "P1-0002"
    assert Post.stop(current.(p)) == "A"
    assert Post.cargo_kg(current.(p)) == 0
    GenServer.stop(p)
  end

  test "only one custodian, and the loaded mass follows the physical parcel" do
    w = one()
    s = hd(w.skiffs)

    assert Map.keys(Map.from_struct(s.current_delivery.directive)) |> Enum.sort() == [
             :destination,
             :id,
             :payload_id,
             :pickup
           ]

    p = %{w.post_a[s.current_delivery.directive.payload_id] | mass: Loom.Mass.kg(47)}
    w = %{w | post_a: %{p.id => p}}
    assert Loom.Skiff.mass(s) == Loom.Mass.kg(11_000)
    assert s.cargo.payload == nil
    assert {:ok, a} = Flight.settle(w, Flight.visit(s), "collected", 12)
    loaded = hd(a.skiffs)
    assert loaded.cargo.payload == p
    assert s.current_delivery.directive == loaded.current_delivery.directive
    assert a.post_a == %{}
    assert Loom.Skiff.mass(loaded) == Loom.Mass.kg(11_047)
    assert {:ok, b} = Flight.settle(a, Flight.visit(loaded), "delivered", 15)
    empty = hd(b.skiffs)
    assert empty.cargo.payload == nil
    assert b.post_b["1"] == p
    assert b.post_a[empty.current_delivery.directive.payload_id].id != p.id
    assert empty.current_delivery.directive.id != s.current_delivery.directive.id
    assert Loom.Skiff.mass(empty) == Loom.Mass.kg(11_000)
    assert :hold == Flight.settle(b, Flight.visit(loaded), "delivered", 16)
  end

  test "all eight lanes keep distinct parcels over repeated trips" do
    w = Loom.Universe.new(0)

    ready = %{
      w
      | skiffs: Enum.map(w.skiffs, &%{&1 | activity: %Loom.MailRun{}})
    }

    final =
      Enum.reduce(1..8, ready, fn round, world ->
        Enum.reduce(world.skiffs, world, fn s, acc ->
          t = round * 20 + s.id
          p = Post.parcel(acc, s)
          {:ok, carrying} = Flight.settle(acc, Flight.visit(s), "collected", t)
          courier = Enum.find(carrying.skiffs, &(&1.id == s.id))
          assert Post.parcel(carrying, courier) == p
          assert :hold == Flight.settle(carrying, Flight.visit(s), "collected", t)
          {:ok, next} = Flight.settle(carrying, Flight.visit(courier), "delivered", t + 1)
          assert next.post_b[to_string(s.id)] == p
          next
        end)
      end)

    assert Enum.all?(final.skiffs, &(&1.deliveries == 8 and &1.cargo.payload == nil))
    assert map_size(final.post_a) == 8
    assert map_size(final.post_b) == 8

    assert Enum.uniq_by(Map.values(final.post_a) ++ Map.values(final.post_b), & &1.id) |> length() ==
             16
  end

  test "an older fuel-only snapshot starts with empty hulls", %{tmp_dir: dir} do
    path = Path.join(dir, "before.json")
    Snapshot.save!(path, one())
    before = Jason.decode!(File.read!(path))

    old =
      update_in(before, ["world", "skiffs"], fn rows ->
        Enum.map(rows, &Map.drop(&1, ["deliveries", "picked_at", "delivered_at"]))
      end)

    old =
      old
      |> update_in(["world", "skiffs"], fn rows ->
        Enum.map(rows, &Map.drop(&1, ["directive", "payload", "dry_mass_kg"]))
      end)
      |> update_in(["world"], &Map.drop(&1, ["post_a", "post_b"]))

    File.write!(path, Jason.encode!(old))
    assert Snapshot.load!(path, 20) == one()
  end
end
