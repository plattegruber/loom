defmodule LoomWeb.Models do
  @moduledoc """
  The 3D models Mission Control may serve. They are private assets, kept beside the
  snapshot and outside Git and the release. A page without its models shows its stills.
  """

  @served ~w(argosy.glb skiff-fleet.glb dispatch-pod.glb)

  @doc "The only files the web server may read from the folder."
  @spec served() :: [String.t()]
  def served, do: @served

  @doc "The folder that may hold the models. It follows the snapshot onto the production volume."
  @spec folder() :: String.t()
  def folder do
    Application.fetch_env!(:loom, :snapshot)
    |> Path.expand()
    |> Path.dirname()
    |> Path.join("models")
  end

  @doc "True when every named file is there, so a page never shows part of a vessel."
  @spec present?([String.t()]) :: boolean()
  def present?(names), do: Enum.all?(names, &(folder() |> Path.join(&1) |> File.regular?()))
end
