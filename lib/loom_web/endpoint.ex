defmodule LoomWeb.Endpoint do
  @moduledoc "HTTP and LiveView transport for Mission Control."
  use Phoenix.Endpoint, otp_app: :loom

  @session [
    store: :cookie,
    key: "_loom",
    signing_salt: "watch001",
    same_site: "Lax",
    secure: Application.compile_env!(:loom, :secure_cookie)
  ]
  socket "/live", Phoenix.LiveView.Socket, websocket: [connect_info: [session: @session]]

  plug :readiness
  plug Plug.Static, at: "/vendor", from: :phoenix, only: ~w(phoenix.min.js)
  plug Plug.Static, at: "/vendor", from: :phoenix_live_view, only: ~w(phoenix_live_view.min.js)

  plug Plug.Static,
    at: "/",
    from: :loom,
    only: ~w(mission.css quay.css mission.js chart.js art ui)

  # Only the named models. Their folder sits next to the private snapshot.
  plug Plug.Static,
    at: "/models",
    from: {LoomWeb.Models, :folder, []},
    only: LoomWeb.Models.served()

  plug Plug.Session, @session
  plug LoomWeb.Router

  defp readiness(%{method: "GET", path_info: ["healthz"]} = conn, _opts) do
    Loom.Watch.read()
    conn |> send_resp(200, "ok") |> halt()
  catch
    :exit, _ -> conn |> send_resp(503, "unavailable") |> halt()
  end

  defp readiness(conn, _opts), do: conn
end

defmodule LoomWeb.ErrorHTML do
  @moduledoc false
  def render(template, _assigns), do: Phoenix.Controller.status_message_from_template(template)
end
