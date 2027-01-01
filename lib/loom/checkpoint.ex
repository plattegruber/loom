defmodule Loom.Checkpoint do
  @moduledoc """
  Single-writer startup recovery. On Windows a stopped replacement can
  leave only the synced sibling. The committed file always wins. Decode
  the entire candidate before promoting it. A damaged save stops startup.
  """
  def present?(path), do: File.exists?(path) or File.exists?(path <> ".tmp")

  def read(path, decode, initial) do
    case File.read(path) do
      {:ok, bytes} -> decode.(bytes)
      {:error, :enoent} -> recover(path, decode, initial)
      {:error, reason} -> raise File.Error, reason: reason, action: "read", path: path
    end
  end

  defp recover(path, decode, initial) do
    temp = path <> ".tmp"

    case File.read(temp) do
      {:ok, bytes} ->
        value = decode.(bytes)
        File.rename!(temp, path)
        value

      {:error, :enoent} ->
        initial.()

      {:error, reason} ->
        raise File.Error, reason: reason, action: "read", path: temp
    end
  end
end
