defmodule AiVoiceAgentWeb.Router do
  use AiVoiceAgentWeb, :router

  import AiVoiceAgentWeb.Plugs.Auth

  # ──────────────────────────────────────────────────────────────────────────
  # Pipelines
  # ──────────────────────────────────────────────────────────────────────────

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {AiVoiceAgentWeb.Layouts, :root}
    plug :protect_from_forgery
    plug :put_secure_browser_headers
    plug :fetch_current_user
  end

  pipeline :api do
    plug :accepts, ["json"]
    plug :fetch_session
  end

  pipeline :api_auth do
    plug AiVoiceAgentWeb.Plugs.ApiAuth
  end

  pipeline :jwt_auth do
    plug AiVoiceAgentWeb.Plugs.JwtAuth
  end

  # No CSRF for Twilio webhooks (Twilio signs requests instead)
  pipeline :twilio do
    plug :accepts, ["xml", "json", "html"]
    plug AiVoiceAgentWeb.Plugs.TwilioSignature
  end

  # ──────────────────────────────────────────────────────────────────────────
  # Browser (LiveView dashboard)
  # ──────────────────────────────────────────────────────────────────────────

  scope "/", AiVoiceAgentWeb do
    pipe_through :browser

    get "/", PageController, :home

    # Auth
    get "/login", AuthController, :login
    post "/login", AuthController, :create_session
    delete "/logout", AuthController, :destroy_session
    get "/register", AuthController, :register
    post "/register", AuthController, :create_user
  end

  scope "/dashboard", AiVoiceAgentWeb do
    pipe_through [:browser, :require_authenticated_user]

    # Main dashboard
    live "/", DashboardLive, :index

    # Voice Agents
    live "/agents", AgentsLive.Index, :index
    live "/agents/new", AgentsLive.New, :new
    live "/agents/:id", AgentsLive.Show, :show
    live "/agents/:id/edit", AgentsLive.Edit, :edit
    live "/agents/:id/voice-clone", AgentsLive.VoiceClone, :voice_clone

    # Calls
    live "/calls", CallsLive.Index, :index
    live "/calls/:id", CallsLive.Show, :show
    live "/calls/active", CallsLive.Active, :active

    # Campaigns
    live "/campaigns", CampaignsLive.Index, :index
    live "/campaigns/new", CampaignsLive.New, :new
    live "/campaigns/:id", CampaignsLive.Show, :show
    live "/campaigns/:id/contacts", CampaignsLive.Contacts, :contacts

    # Contacts
    live "/contacts", ContactsLive.Index, :index
    live "/contacts/import", ContactsLive.Import, :import
    live "/contacts/:id", ContactsLive.Show, :show

    # Analytics
    live "/analytics", AnalyticsLive.Index, :index
    live "/analytics/calls", AnalyticsLive.Calls, :calls
    live "/analytics/agents", AnalyticsLive.Agents, :agents

    # CRM Integrations
    live "/integrations", IntegrationsLive.Index, :index
    live "/integrations/zoho/connect", IntegrationsLive.ZohoConnect, :zoho
    live "/integrations/bitrix24/connect", IntegrationsLive.Bitrix24Connect, :bitrix24
    live "/integrations/salesforce/connect", IntegrationsLive.SalesforceConnect, :sf

    # Settings
    live "/settings", SettingsLive.Index, :index
    live "/settings/api-keys", SettingsLive.ApiKeys, :api_keys
    live "/settings/webhooks", SettingsLive.Webhooks, :webhooks
    live "/settings/billing", SettingsLive.Billing, :billing
  end

  # ──────────────────────────────────────────────────────────────────────────
  # REST API (for external integrations)
  # ──────────────────────────────────────────────────────────────────────────

  scope "/api/v1", AiVoiceAgentWeb.Api do
    pipe_through [:api, :api_auth]

    # Agents
    resources "/agents", AgentController, except: [:new, :edit]
    post "/agents/:id/clone-voice", AgentController, :clone_voice

    # Calls
    resources "/calls", CallController, only: [:index, :show, :create]
    post "/calls/:id/end", CallController, :end_call
    get "/calls/:id/transcript", CallController, :transcript

    # Campaigns
    resources "/campaigns", CampaignController, except: [:new, :edit]
    post "/campaigns/:id/start", CampaignController, :start
    post "/campaigns/:id/pause", CampaignController, :pause
    post "/campaigns/:id/contacts", CampaignController, :add_contacts

    # Contacts
    resources "/contacts", ContactController, except: [:new, :edit]
    post "/contacts/import", ContactController, :import_csv

    # Analytics
    get "/analytics/overview", AnalyticsController, :overview
    get "/analytics/calls", AnalyticsController, :calls
    get "/analytics/agents/:id", AnalyticsController, :agent_stats
  end

  # ──────────────────────────────────────────────────────────────────────────
  # Twilio Webhooks
  # ──────────────────────────────────────────────────────────────────────────

  scope "/twilio", AiVoiceAgentWeb.Twilio do
    pipe_through :twilio

    # Inbound call handler (returns TwiML)
    post "/voice/inbound", VoiceController, :inbound

    # Outbound call connects
    post "/voice/outbound", VoiceController, :outbound

    # Media Stream WebSocket upgrade
    get "/stream/:call_id", StreamController, :websocket

    # Status callbacks
    post "/status", StatusController, :update
    post "/recording", RecordingController, :callback
  end

  # ──────────────────────────────────────────────────────────────────────────
  # CRM OAuth Callbacks
  # ──────────────────────────────────────────────────────────────────────────

  scope "/oauth", AiVoiceAgentWeb do
    pipe_through [:browser, :require_authenticated_user]

    get "/zoho/callback", OAuthController, :zoho_callback
    get "/salesforce/callback", OAuthController, :salesforce_callback
    get "/hubspot/callback", OAuthController, :hubspot_callback
  end

  # ──────────────────────────────────────────────────────────────────────────
  # Phoenix LiveDashboard (dev only)
  # ──────────────────────────────────────────────────────────────────────────

  if Application.compile_env(:ai_voice_agent, :dev_routes) do
    import Phoenix.LiveDashboard.Router

    scope "/dev" do
      pipe_through :browser
      live_dashboard "/dashboard", metrics: AiVoiceAgentWeb.Telemetry
    end
  end
end
