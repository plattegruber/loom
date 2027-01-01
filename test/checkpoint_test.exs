defmodule Loom.CheckpointTest do
  use ExUnit.Case, async: true
  alias Loom.{Snapshot, Flight, Checkpoint}
  @moduletag :tmp_dir
  test "recover the completed flight and foreman siblings, never supersede an existing file", %{
    tmp_dir: dir
  } do
    for name <- ["flight", "ring.foreman"] do
      path = Path.join(dir, name)
      data = %{tick: 17}
      Flight.save(path, data)
      File.rename!(path, path <> ".tmp")
      assert Checkpoint.present?(path)
      assert Flight.load(path) == data
      assert File.exists?(path)
      File.write!(path <> ".tmp", :erlang.term_to_binary(%{tick: 88}))
      assert Flight.load(path) == data
    end
  end

  test "a corrupt or partial sibling cannot initialize a fresh watch", %{tmp_dir: dir} do
    path = Path.join(dir, "watch")
    File.write!(path <> ".tmp", "{")
    assert_raise Jason.DecodeError, fn -> Snapshot.load!(path, 7) end
    refute File.exists?(path)
    assert_raise ArgumentError, fn -> Flight.load(path) end
    refute File.exists?(path)
    w = Loom.Universe.new(100)
    Snapshot.save!(path, w)
    File.rename!(path, path <> ".tmp")
    assert Snapshot.load!(path, 100).at == w.at
    assert File.exists?(path)
  end
end
