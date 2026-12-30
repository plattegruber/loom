import Config

config :loom, LoomWeb.Endpoint,
  url: [host: "localhost"],
  adapter: Bandit.PhoenixAdapter,
  pubsub_server: Loom.PubSub,
  live_view: [signing_salt: "argosy01"],
  render_errors: [formats: [html: LoomWeb.ErrorHTML], layout: false]

config :loom, :start_world, config_env() != :test
config :loom, :secure_cookie, config_env() == :prod
config :logger, level: if(config_env() == :test, do: :warning, else: :info)
