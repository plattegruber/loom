defmodule LoomWeb.Router do
  @moduledoc "Mission Control navigation. Loading a page never changes the watch."
  use Phoenix.Router
  import Phoenix.LiveView.Router

  import Phoenix.Controller,
    only: [protect_from_forgery: 2, put_secure_browser_headers: 2, put_root_layout: 2]

  pipeline :browser do
    plug :fetch_query_params
    plug :fetch_session
    plug :protect_from_forgery
    plug :put_secure_browser_headers
    plug :put_root_layout, html: {LoomWeb.Layout, :root}
  end

  scope "/" do
    pipe_through :browser
    live "/", LoomWeb.MissionLive, :quay
    live "/watch", LoomWeb.MissionLive, :watch
    live "/fleet/:id", LoomWeb.MissionLive, :fleet
    live "/radio", LoomWeb.MissionLive, :radio
    live "/map", LoomWeb.MissionLive, :map
    live "/map/:id", LoomWeb.MissionLive, :map
    live "/refinery", LoomWeb.MissionLive, :refinery
    live "/returns", LoomWeb.MissionLive, :returns
    live "/works", LoomWeb.MissionLive, :works
    live "/ashgrove", LoomWeb.MissionLive, :ashgrove
    live "/forecast", LoomWeb.MissionLive, :forecast
  end
end
