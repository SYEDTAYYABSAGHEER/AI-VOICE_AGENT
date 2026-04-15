import Config

config :ai_voice_agent, AiVoiceAgent.Repo,
  username: System.get_env("DB_USER", "postgres"),
  password: System.get_env("DB_PASSWORD", "postgres"),
  hostname: System.get_env("DB_HOST", "localhost"),
  database: "ai_voice_agent_dev",
  stacktrace: true,
  show_sensitive_data_on_connection_error: true,
  pool_size: 10

config :ai_voice_agent, AiVoiceAgentWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4000],
  check_origin: false,
  code_reloader: true,
  debug_errors: true,
  secret_key_base: "dev_secret_key_base_change_in_production_must_be_64_chars_long_xx",
  watchers: [
    esbuild: {Esbuild, :install_and_run, [:default, ~w(--sourcemap=inline --watch)]},
    tailwind: {Tailwind, :install_and_run, [:default, ~w(--watch)]}
  ]

config :ai_voice_agent, AiVoiceAgentWeb.Endpoint,
  live_reload: [
    patterns: [
      ~r"priv/static/.*(js|css|png|jpeg|jpg|gif|svg)$",
      ~r"priv/gettext/.*(po)$",
      ~r"lib/ai_voice_agent_web/(controllers|live|components)/.*(ex|heex)$"
    ]
  ]

config :ai_voice_agent, :redis_url, System.get_env("REDIS_URL", "redis://localhost:6379")

config :logger, :console, format: "[$level] $message\n"
config :phoenix, :plug_init_mode, :runtime
config :phoenix_live_view, :debug_heex_annotations, true

# External API Keys (use .env in dev)
config :ai_voice_agent, :twilio,
  account_sid: System.get_env("TWILIO_ACCOUNT_SID", "AC_dev_placeholder"),
  auth_token: System.get_env("TWILIO_AUTH_TOKEN", "dev_placeholder"),
  phone_number: System.get_env("TWILIO_PHONE_NUMBER", "+1234567890"),
  webhook_base_url: System.get_env("WEBHOOK_BASE_URL", "https://your-ngrok-url.ngrok.io")

config :ai_voice_agent, :openai,
  api_key: System.get_env("OPENAI_API_KEY", "sk-dev-placeholder"),
  model: "gpt-4o",
  whisper_model: "whisper-1"

config :ai_voice_agent, :elevenlabs,
  api_key: System.get_env("ELEVENLABS_API_KEY", "el-dev-placeholder"),
  base_url: "https://api.elevenlabs.io/v1"

config :ai_voice_agent, :deepgram,
  api_key: System.get_env("DEEPGRAM_API_KEY", "dg-dev-placeholder"),
  base_url: "wss://api.deepgram.com/v1"

config :ai_voice_agent, :sarvam_ai,
  api_key: System.get_env("SARVAM_API_KEY", "sarvam-dev-placeholder"),
  base_url: "https://api.sarvam.ai/v1"

config :ai_voice_agent, :bhashini,
  api_key: System.get_env("BHASHINI_API_KEY", "bhashini-dev-placeholder"),
  base_url: "https://dhruva-api.bhashini.gov.in/services/inference"

config :ai_voice_agent, :crm,
  zoho_client_id: System.get_env("ZOHO_CLIENT_ID"),
  zoho_client_secret: System.get_env("ZOHO_CLIENT_SECRET"),
  zoho_redirect_uri: System.get_env("ZOHO_REDIRECT_URI", "http://localhost:4000/auth/zoho/callback"),
  bitrix24_webhook_url: System.get_env("BITRIX24_WEBHOOK_URL"),
  salesforce_client_id: System.get_env("SALESFORCE_CLIENT_ID"),
  salesforce_client_secret: System.get_env("SALESFORCE_CLIENT_SECRET")

config :ex_aws,
  access_key_id: System.get_env("AWS_ACCESS_KEY_ID", "dev"),
  secret_access_key: System.get_env("AWS_SECRET_ACCESS_KEY", "dev"),
  region: System.get_env("AWS_REGION", "ap-south-1"),
  s3: [bucket: System.get_env("S3_BUCKET", "ai-voice-agent-dev")]
