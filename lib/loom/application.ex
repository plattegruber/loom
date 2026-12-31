defmodule Loom.Application do
  @moduledoc "Supervises the independent watch and Mission Control endpoint."
  use Application

  @impl true
  def start(_type, _args) do
    watches =
      if Application.fetch_env!(:loom, :start_world) do
        key = System.get_env("LOOM_FLIGHT_KEY")

        [
          {Loom.Watch,
           name: Loom.Watch,
           tank_bank: true,
           path: Application.fetch_env!(:loom, :snapshot),
           physical: not is_nil(key)}
        ] ++ Loom.Flight.children(key) ++ Loom.RingStation.children(key)
      else
        []
      end

    children = watches ++ [{Phoenix.PubSub, name: Loom.PubSub}, LoomWeb.Endpoint]
    Supervisor.start_link(children, strategy: :one_for_one, name: Loom.Supervisor)
  end
end
