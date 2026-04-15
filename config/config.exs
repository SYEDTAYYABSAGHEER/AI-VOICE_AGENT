import Config

config :ai_voice_agent,
  ecto_repos: [AiVoiceAgent.Repo],
  generators: [timestamp_type: :utc_datetime]

config :ai_voice_agent, AiVoiceAgentWeb.Endpoint,
  url: [host: "localhost"],
  adapter: Phoenix.Endpoint.Cowboy2Adapter,
  render_errors: [
    formats: [html: AiVoiceAgentWeb.ErrorHTML, json: AiVoiceAgentWeb.ErrorJSON],
    layout: false
  ],
  pubsub_server: AiVoiceAgent.PubSub,
  live_view: [signing_salt: "voice_agent_salt"]

config :ai_voice_agent, AiVoiceAgent.Mailer, adapter: Swoosh.Adapters.Local

config :esbuild,
  version: "0.17.11",
  default: [
    args: ~w(js/app.js --bundle --target=es2017 --outdir=../priv/static/assets
             --external:/fonts/* --external:/images/*),
    cd: Path.expand("../assets", __DIR__),
    env: %{"NODE_PATH" => Path.expand("../deps", __DIR__)}
  ]

config :tailwind,
  version: "3.3.0",
  default: [
    args: ~w(
      --config=tailwind.config.js
      --input=css/app.css
      --output=../priv/static/assets/app.css
    ),
    cd: Path.expand("../assets", __DIR__)
  ]

config :logger, :console,
  format: "$time $metadata[$level] $message\n",
  metadata: [:request_id, :call_id, :agent_id]

config :phoenix, :json_library, Jason

# Oban background jobs
config :ai_voice_agent, Oban,
  repo: AiVoiceAgent.Repo,
  plugins: [
    Oban.Plugins.Pruner,
    {Oban.Plugins.Cron,
     crontab: [
       {"*/5 * * * *", AiVoiceAgent.Workers.CampaignScheduler},
       {"0 * * * *", AiVoiceAgent.Workers.AnalyticsAggregator},
       {"*/30 * * * *", AiVoiceAgent.Workers.CrmSyncWorker}
     ]}
  ],
  queues: [
    default: 10,
    calls: 50,
    voice_clone: 5,
    crm_sync: 20,
    campaigns: 30,
    analytics: 10
  ]

# Guardian JWT Auth
config :ai_voice_agent, AiVoiceAgent.Auth.Guardian,
  issuer: "ai_voice_agent",
  secret_key: System.get_env("GUARDIAN_SECRET_KEY", "dev_secret_change_in_prod")

import_config "#{config_env()}.exs"
