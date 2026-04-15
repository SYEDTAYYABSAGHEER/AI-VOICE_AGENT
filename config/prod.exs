import Config

config :ai_voice_agent, AiVoiceAgentWeb.Endpoint,
  url: [host: System.get_env("PHX_HOST", "example.com"), port: 443, scheme: "https"],
  http: [
    ip: {0, 0, 0, 0, 0, 0, 0, 0},
    port: String.to_integer(System.get_env("PORT") || "4000")
  ],
  secret_key_base: System.fetch_env!("SECRET_KEY_BASE"),
  server: true

config :logger, level: :info

config :ai_voice_agent, AiVoiceAgent.Repo,
  url: System.fetch_env!("DATABASE_URL"),
  pool_size: String.to_integer(System.get_env("POOL_SIZE") || "10"),
  ssl: true

config :ai_voice_agent, :redis_url, System.fetch_env!("REDIS_URL")

config :ai_voice_agent, :twilio,
  account_sid: System.fetch_env!("TWILIO_ACCOUNT_SID"),
  auth_token: System.fetch_env!("TWILIO_AUTH_TOKEN"),
  phone_number: System.fetch_env!("TWILIO_PHONE_NUMBER"),
  webhook_base_url: System.fetch_env!("WEBHOOK_BASE_URL")

config :ai_voice_agent, :openai,
  api_key: System.fetch_env!("OPENAI_API_KEY"),
  model: System.get_env("OPENAI_MODEL", "gpt-4o"),
  whisper_model: "whisper-1"

config :ai_voice_agent, :elevenlabs,
  api_key: System.fetch_env!("ELEVENLABS_API_KEY"),
  base_url: "https://api.elevenlabs.io/v1"

config :ai_voice_agent, :deepgram,
  api_key: System.fetch_env!("DEEPGRAM_API_KEY"),
  base_url: "wss://api.deepgram.com/v1"

config :ai_voice_agent, :sarvam_ai,
  api_key: System.fetch_env!("SARVAM_API_KEY"),
  base_url: "https://api.sarvam.ai/v1"

config :ai_voice_agent, :bhashini,
  api_key: System.fetch_env!("BHASHINI_API_KEY"),
  base_url: "https://dhruva-api.bhashini.gov.in/services/inference"

config :ai_voice_agent, :crm,
  zoho_client_id: System.get_env("ZOHO_CLIENT_ID"),
  zoho_client_secret: System.get_env("ZOHO_CLIENT_SECRET"),
  zoho_redirect_uri: System.get_env("ZOHO_REDIRECT_URI"),
  bitrix24_webhook_url: System.get_env("BITRIX24_WEBHOOK_URL"),
  salesforce_client_id: System.get_env("SALESFORCE_CLIENT_ID"),
  salesforce_client_secret: System.get_env("SALESFORCE_CLIENT_SECRET")

config :ex_aws,
  access_key_id: System.fetch_env!("AWS_ACCESS_KEY_ID"),
  secret_access_key: System.fetch_env!("AWS_SECRET_ACCESS_KEY"),
  region: System.get_env("AWS_REGION", "ap-south-1"),
  s3: [bucket: System.fetch_env!("S3_BUCKET")]
