defmodule AiVoiceAgent.Application do
  @moduledoc """
  OTP Application supervisor for AI Voice Agent Platform.
  Manages all supervised processes including the Phoenix endpoint,
  call supervisors, Oban job queue, and Redis connections.
  """
  use Application

  @impl true
  def start(_type, _args) do
    children = [
      # DB
      AiVoiceAgent.Repo,

      # DNS clustering (for distributed deployments)
      {DNSCluster, query: Application.get_env(:ai_voice_agent, :dns_cluster_query) || :ignore},

      # PubSub
      {Phoenix.PubSub, name: AiVoiceAgent.PubSub},

      # Finch HTTP client
      {Finch, name: AiVoiceAgent.Finch},

      # Redis connection pool
      {Redix, {Application.get_env(:ai_voice_agent, :redis_url, "redis://localhost:6379"),
               [name: :redix]}},

      # Background job queue (Oban)
      {Oban, Application.fetch_env!(:ai_voice_agent, Oban)},

      # Active call supervisor (OTP supervisor for ongoing calls)
      AiVoiceAgent.Calls.CallSupervisor,

      # Voice clone registry
      AiVoiceAgent.Voice.CloneRegistry,

      # Language detection cache
      AiVoiceAgent.Voice.LanguageCache,

      # Telephony event handler
      AiVoiceAgent.Calls.TelephonyEventHandler,

      # Mailer
      {Swoosh.Adapters.Local, [mailbox: AiVoiceAgent.Mailer]},

      # Phoenix Endpoint (must be last)
      AiVoiceAgentWeb.Endpoint
    ]

    opts = [strategy: :one_for_one, name: AiVoiceAgent.Supervisor]
    Supervisor.start_link(children, opts)
  end

  @impl true
  def config_change(changed, _new, removed) do
    AiVoiceAgentWeb.Endpoint.config_change(changed, removed)
    :ok
  end
end
