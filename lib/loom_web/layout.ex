defmodule LoomWeb.Layout do
  @moduledoc false
  use Phoenix.Component

  def root(assigns) do
    ~H"""
    <!DOCTYPE html>
    <html lang="en">
      <head>
        <meta charset="utf-8" />
        <meta name="viewport" content="width=device-width, initial-scale=1" />
        <meta name="csrf-token" content={Plug.CSRFProtection.get_csrf_token()} />
        <title>Loom Mission Control</title>
        <link rel="icon" href="/art/mark.svg" />
        <link rel="stylesheet" href="/mission.css" />
        <link rel="stylesheet" href="/ui/loom-ui.css" />
        <link rel="stylesheet" href="/quay.css" />
        <script defer src="/vendor/phoenix.min.js">
        </script>
        <script defer src="/vendor/phoenix_live_view.min.js">
        </script>
        <script defer src="/chart.js">
        </script>
        <script defer src="/mission.js">
        </script>
      </head>
      <body>{@inner_content}</body>
    </html>
    """
  end
end
