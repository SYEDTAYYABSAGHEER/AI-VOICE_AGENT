defmodule AiVoiceAgent.Repo do
  use Ecto.Repo,
    otp_app: :ai_voice_agent,
    adapter: Ecto.Adapters.Postgres
end
