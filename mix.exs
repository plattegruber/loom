defmodule Loom.MixProject do
  use Mix.Project

  def project do
    [
      app: :loom,
      version: "0.0.1",
      aliases: [
        "check.domain": ["run --no-start scripts/check_domain.exs"],
        check: [
          "format --check-formatted",
          "compile --warnings-as-errors",
          "xref graph --label compile-connected --format cycles --fail-above 0",
          "check.domain",
          "test --warnings-as-errors"
        ]
      ],
      elixir: "~> 1.18",
      start_permanent: Mix.env() == :prod,
      deps: [
        {:actor_sync,
         git: "https://github.com/plattegruber/actor-sync.git",
         ref: "9d3f4bb6ed6915b4b2a00a3eaa2117f4f8ec33c4"},
        {:phoenix, "~> 1.8.0"},
        {:phoenix_live_view, "~> 1.1"},
        {:phoenix_html, "~> 4.2"},
        {:bandit, "~> 1.6"},
        {:jason, "~> 1.4"},
        {:lazy_html, "~> 0.1", only: :test}
      ]
    ]
  end

  def cli, do: [preferred_envs: [check: :test, "check.domain": :test]]

  def application do
    [mod: {Loom.Application, []}, extra_applications: [:logger, :crypto]]
  end
end
