import Config

config :loom, :snapshot, System.get_env("LOOM_SNAPSHOT", "data/argosy.json")
port = String.to_integer(System.get_env("PORT", "4000"))

config :loom, LoomWeb.Endpoint,
  server: config_env() != :test and System.get_env("LOOM_HEADLESS") != "1",
  http: [ip: {127, 0, 0, 1}, port: port],
  check_origin: ["http://localhost:#{port}", "http://127.0.0.1:#{port}"],
  secret_key_base: Base.encode64(:crypto.strong_rand_bytes(64))
