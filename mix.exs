defmodule AiVoiceAgent.MixProject do
  use Mix.Project

  def project do
    [
      app: :ai_voice_agent,
      version: "1.0.0",
      elixir: "~> 1.15",
      elixirc_paths: elixirc_paths(Mix.env()),
      start_permanent: Mix.env() == :prod,
      aliases: aliases(),
      deps: deps()
    ]
  end

  def application do
    [
      mod: {AiVoiceAgent.Application, []},
      extra_applications: [:logger, :runtime_tools, :os_mon]
    ]
  end

  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_), do: ["lib"]

  defp deps do
    [
      # Phoenix Core
      {:phoenix, "~> 1.7.10"},
      {:phoenix_ecto, "~> 4.4"},
      {:ecto_sql, "~> 3.10"},
      {:postgrex, ">= 0.0.0"},
      {:phoenix_html, "~> 3.3"},
      {:phoenix_live_reload, "~> 1.2", only: :dev},
      {:phoenix_live_view, "~> 0.20.1"},
      {:phoenix_live_dashboard, "~> 0.8.2"},
      {:swoosh, "~> 1.3"},
      {:finch, "~> 0.13"},
      {:telemetry_metrics, "~> 0.6"},
      {:telemetry_poller, "~> 1.0"},
      {:gettext, "~> 0.20"},
      {:jason, "~> 1.2"},
      {:dns_cluster, "~> 0.1.1"},
      {:plug_cowboy, "~> 2.5"},
      {:cors_plug, "~> 3.0"},

      # Auth
      {:bcrypt_elixir, "~> 3.0"},
      {:guardian, "~> 2.3"},
      {:guardian_db, "~> 2.1"},

      # Background Jobs
      {:oban, "~> 2.16"},

      # HTTP Client
      {:req, "~> 0.4"},

      # Telephony (Twilio)
      {:ex_twilio, "~> 0.9"},

      # Redis
      {:redix, "~> 1.2"},

      # AI / OpenAI
      {:openai_ex, "~> 0.5"},

      # OAuth2 for CRM integrations
      {:oauth2, "~> 2.0"},

      # AWS S3 for voice file storage
      {:ex_aws, "~> 2.4"},
      {:ex_aws_s3, "~> 2.4"},
      {:sweet_xml, "~> 0.7"},
      {:hackney, "~> 1.18"},

      # Utilities
      {:uuid, "~> 1.1"},
      {:timex, "~> 3.7"},
      {:csv, "~> 3.0"},
      {:number, "~> 1.0"},

      # Dev / Test
      {:ex_machina, "~> 2.7", only: :test},
      {:mox, "~> 1.0", only: :test},
      {:faker, "~> 0.17", only: [:dev, :test]},
      {:credo, "~> 1.7", only: [:dev, :test], runtime: false}
    ]
  end

  defp aliases do
    [
      setup: ["deps.get", "ecto.setup", "assets.setup", "assets.build"],
      "ecto.setup": ["ecto.create", "ecto.migrate", "run priv/repo/seeds.exs"],
      "ecto.reset": ["ecto.drop", "ecto.setup"],
      test: ["ecto.create --quiet", "ecto.migrate --quiet", "test"],
      "assets.setup": ["tailwind.install --if-missing", "esbuild.install --if-missing"],
      "assets.build": ["tailwind default", "esbuild default"],
      "assets.deploy": [
        "tailwind default --minify",
        "esbuild default --minify",
        "phx.digest"
      ]
    ]
  end
end
