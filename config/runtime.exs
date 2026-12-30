import Config

port = String.to_integer(System.get_env("PORT", "4000"))

config :loom, LoomWeb.Endpoint,
  server: config_env() != :test and System.get_env("LOOM_HEADLESS") != "1"

if config_env() == :prod and System.get_env("PHX_HOST") do
  host = System.fetch_env!("PHX_HOST")
  config :loom, :snapshot, System.fetch_env!("LOOM_SNAPSHOT")

  config :loom, LoomWeb.Endpoint,
    url: [host: host, scheme: "https", port: 443],
    http: [ip: {0, 0, 0, 0}, port: port],
    check_origin: ["https://#{host}"],
    secret_key_base: System.fetch_env!("SECRET_KEY_BASE")
else
  config :loom, :snapshot, System.get_env("LOOM_SNAPSHOT", "data/argosy.json")

  config :loom, LoomWeb.Endpoint,
    http: [ip: {127, 0, 0, 1}, port: port],
    check_origin: ["http://localhost:#{port}", "http://127.0.0.1:#{port}"],
    secret_key_base: Base.encode64(:crypto.strong_rand_bytes(64))
end
