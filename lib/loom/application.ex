defmodule Loom.Application do
  @moduledoc "Supervises the independent watch and local Mission Control endpoint."
  use Application

  @impl true
  def start(_type, _args) do
    watches =
      if Application.fetch_env!(:loom, :start_world) do
        [{Loom.Watch, name: Loom.Watch, path: Application.fetch_env!(:loom, :snapshot)}]
      else
        []
      end

    children = watches ++ [{Phoenix.PubSub, name: Loom.PubSub}, LoomWeb.Endpoint]
    Supervisor.start_link(children, strategy: :one_for_one, name: Loom.Supervisor)
  end
end
