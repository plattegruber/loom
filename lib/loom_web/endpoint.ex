defmodule LoomWeb.Endpoint do
  @moduledoc "Loopback-only HTTP and LiveView transport for Mission Control."
  use Phoenix.Endpoint, otp_app: :loom

  @session [store: :cookie, key: "_loom", signing_salt: "watch001", same_site: "Lax"]
  socket "/live", Phoenix.LiveView.Socket, websocket: [connect_info: [session: @session]]

  plug Plug.Static, at: "/vendor", from: :phoenix, only: ~w(phoenix.min.js)
  plug Plug.Static, at: "/vendor", from: :phoenix_live_view, only: ~w(phoenix_live_view.min.js)
  plug Plug.Static, at: "/", from: :loom, only: ~w(mission.css mission.js art)
  plug Plug.Session, @session
  plug LoomWeb.Router
end

defmodule LoomWeb.ErrorHTML do
  @moduledoc false
  def render(template, _assigns), do: Phoenix.Controller.status_message_from_template(template)
end
