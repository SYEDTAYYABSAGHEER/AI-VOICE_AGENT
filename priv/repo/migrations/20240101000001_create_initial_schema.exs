defmodule AiVoiceAgent.Repo.Migrations.CreateInitialSchema do
  use Ecto.Migration

  def change do
    # ─── EXTENSIONS ────────────────────────────────────────────────────────────
    execute "CREATE EXTENSION IF NOT EXISTS \"uuid-ossp\"", "SELECT 1"
    execute "CREATE EXTENSION IF NOT EXISTS \"pg_trgm\"", "SELECT 1"

    # ─── USERS ─────────────────────────────────────────────────────────────────
    create table(:users, primary_key: false) do
      add :id, :binary_id, primary_key: true, default: fragment("uuid_generate_v4()")
      add :email, :string, null: false
      add :name, :string, null: false
      add :password_hash, :string, null: false
      add :role, :string, default: "admin"           # admin | agent | viewer
      add :organization_id, :binary_id
      add :is_active, :boolean, default: true
      add :last_login_at, :utc_datetime
      timestamps(type: :utc_datetime)
    end

    create unique_index(:users, [:email])

    # ─── ORGANIZATIONS ──────────────────────────────────────────────────────────
    create table(:organizations, primary_key: false) do
      add :id, :binary_id, primary_key: true, default: fragment("uuid_generate_v4()")
      add :name, :string, null: false
      add :slug, :string, null: false
      add :plan, :string, default: "starter"          # starter | growth | enterprise
      add :twilio_account_sid, :string
      add :twilio_auth_token, :string
      add :phone_numbers, {:array, :string}, default: []
      add :settings, :map, default: %{}
      add :is_active, :boolean, default: true
      timestamps(type: :utc_datetime)
    end

    create unique_index(:organizations, [:slug])

    # ─── VOICE AGENTS ──────────────────────────────────────────────────────────
    create table(:voice_agents, primary_key: false) do
      add :id, :binary_id, primary_key: true, default: fragment("uuid_generate_v4()")
      add :organization_id, references(:organizations, type: :binary_id), null: false
      add :name, :string, null: false
      add :description, :text
      add :is_active, :boolean, default: true

      # Voice configuration
      add :voice_provider, :string, default: "elevenlabs"  # elevenlabs | azure | sarvam | google
      add :voice_id, :string           # ElevenLabs voice_id or cloned voice ID
      add :voice_name, :string
      add :is_cloned_voice, :boolean, default: false
      add :cloning_status, :string, default: "none"  # none | processing | ready | failed

      # Language config
      add :primary_language, :string, default: "en-IN"
      add :supported_languages, {:array, :string}, default: ["en-IN", "hi-IN"]
      add :auto_detect_language, :boolean, default: true

      # AI / LLM config
      add :llm_provider, :string, default: "openai"        # openai | anthropic | gemini
      add :llm_model, :string, default: "gpt-4o"
      add :system_prompt, :text
      add :temperature, :float, default: 0.7
      add :max_tokens, :integer, default: 500

      # Call behavior
      add :use_case, :string, default: "general"   # lead_gen | support | booking | query
      add :max_call_duration, :integer, default: 1800  # seconds
      add :enable_interruption, :boolean, default: true
      add :silence_timeout, :integer, default: 5
      add :greeting_message, :text
      add :farewell_message, :text
      add :fallback_message, :text

      # Conversation flow (JSON)
      add :conversation_flow, :map, default: %{}

      # CRM settings
      add :crm_integration, :string        # zoho | bitrix24 | salesforce | none
      add :crm_config, :map, default: %{}

      add :stats, :map, default: %{
        "total_calls" => 0,
        "avg_duration" => 0,
        "success_rate" => 0
      }

      timestamps(type: :utc_datetime)
    end

    create index(:voice_agents, [:organization_id])
    create index(:voice_agents, [:is_active])

    # ─── CONTACTS ──────────────────────────────────────────────────────────────
    create table(:contacts, primary_key: false) do
      add :id, :binary_id, primary_key: true, default: fragment("uuid_generate_v4()")
      add :organization_id, references(:organizations, type: :binary_id), null: false
      add :name, :string
      add :phone, :string, null: false
      add :email, :string
      add :language_preference, :string, default: "en-IN"
      add :tags, {:array, :string}, default: []
      add :custom_fields, :map, default: %{}
      add :crm_id, :string         # ID in external CRM
      add :crm_source, :string     # zoho | bitrix24 | salesforce
      add :do_not_call, :boolean, default: false
      add :notes, :text
      add :last_contacted_at, :utc_datetime
      timestamps(type: :utc_datetime)
    end

    create index(:contacts, [:organization_id])
    create index(:contacts, [:phone])
    create unique_index(:contacts, [:organization_id, :phone])

    # ─── CAMPAIGNS ─────────────────────────────────────────────────────────────
    create table(:campaigns, primary_key: false) do
      add :id, :binary_id, primary_key: true, default: fragment("uuid_generate_v4()")
      add :organization_id, references(:organizations, type: :binary_id), null: false
      add :voice_agent_id, references(:voice_agents, type: :binary_id), null: false
      add :name, :string, null: false
      add :description, :text
      add :type, :string, default: "outbound"    # inbound | outbound
      add :status, :string, default: "draft"     # draft | scheduled | running | paused | completed
      add :scheduled_at, :utc_datetime
      add :started_at, :utc_datetime
      add :completed_at, :utc_datetime

      # Dialing settings
      add :concurrent_calls, :integer, default: 5
      add :retry_attempts, :integer, default: 2
      add :retry_interval, :integer, default: 3600  # seconds
      add :call_window_start, :string, default: "09:00"
      add :call_window_end, :string, default: "18:00"
      add :timezone, :string, default: "Asia/Kolkata"

      add :stats, :map, default: %{
        "total_contacts" => 0,
        "dialed" => 0,
        "answered" => 0,
        "completed" => 0,
        "failed" => 0,
        "busy" => 0,
        "no_answer" => 0
      }

      timestamps(type: :utc_datetime)
    end

    create index(:campaigns, [:organization_id])
    create index(:campaigns, [:status])

    # ─── CAMPAIGN CONTACTS ─────────────────────────────────────────────────────
    create table(:campaign_contacts, primary_key: false) do
      add :id, :binary_id, primary_key: true, default: fragment("uuid_generate_v4()")
      add :campaign_id, references(:campaigns, type: :binary_id, on_delete: :delete_all), null: false
      add :contact_id, references(:contacts, type: :binary_id), null: false
      add :status, :string, default: "pending"   # pending | dialing | answered | completed | failed | skipped
      add :attempt_count, :integer, default: 0
      add :last_attempted_at, :utc_datetime
      add :call_id, :binary_id
      timestamps(type: :utc_datetime)
    end

    create index(:campaign_contacts, [:campaign_id])
    create index(:campaign_contacts, [:contact_id])
    create index(:campaign_contacts, [:status])

    # ─── CALLS ─────────────────────────────────────────────────────────────────
    create table(:calls, primary_key: false) do
      add :id, :binary_id, primary_key: true, default: fragment("uuid_generate_v4()")
      add :organization_id, references(:organizations, type: :binary_id), null: false
      add :voice_agent_id, references(:voice_agents, type: :binary_id)
      add :campaign_id, references(:campaigns, type: :binary_id)
      add :contact_id, references(:contacts, type: :binary_id)

      # Telephony
      add :twilio_call_sid, :string
      add :twilio_stream_sid, :string
      add :direction, :string, null: false   # inbound | outbound
      add :from_number, :string
      add :to_number, :string
      add :status, :string, default: "initiated"
      # initiated | ringing | in_progress | completed | failed | busy | no_answer | canceled

      # Timing
      add :initiated_at, :utc_datetime
      add :answered_at, :utc_datetime
      add :ended_at, :utc_datetime
      add :duration_seconds, :integer, default: 0
      add :billable_duration, :integer, default: 0

      # Language
      add :detected_language, :string
      add :language_confidence, :float

      # AI Processing
      add :llm_tokens_used, :integer, default: 0
      add :stt_duration_ms, :integer, default: 0
      add :tts_chars_synthesized, :integer, default: 0

      # Outcome
      add :outcome, :string        # success | failed | voicemail | busy | transferred
      add :sentiment, :string      # positive | neutral | negative
      add :summary, :text
      add :crm_synced, :boolean, default: false
      add :crm_sync_at, :utc_datetime
      add :crm_record_id, :string

      # Recording
      add :recording_url, :string
      add :recording_sid, :string

      # Cost tracking
      add :cost_usd, :float, default: 0.0

      timestamps(type: :utc_datetime)
    end

    create index(:calls, [:organization_id])
    create index(:calls, [:voice_agent_id])
    create index(:calls, [:twilio_call_sid])
    create index(:calls, [:status])
    create index(:calls, [:direction])
    create index(:calls, [:initiated_at])

    # ─── TRANSCRIPTS ───────────────────────────────────────────────────────────
    create table(:transcripts, primary_key: false) do
      add :id, :binary_id, primary_key: true, default: fragment("uuid_generate_v4()")
      add :call_id, references(:calls, type: :binary_id, on_delete: :delete_all), null: false
      add :messages, {:array, :map}, default: []
      # Each message: %{role: "user"|"assistant", content: "...", timestamp: ms, language: "hi-IN", confidence: 0.95}
      timestamps(type: :utc_datetime)
    end

    create unique_index(:transcripts, [:call_id])

    # ─── VOICE CLONE JOBS ──────────────────────────────────────────────────────
    create table(:voice_clone_jobs, primary_key: false) do
      add :id, :binary_id, primary_key: true, default: fragment("uuid_generate_v4()")
      add :organization_id, references(:organizations, type: :binary_id), null: false
      add :voice_agent_id, references(:voice_agents, type: :binary_id)
      add :name, :string, null: false
      add :status, :string, default: "pending"
      # pending | uploading | processing | ready | failed
      add :provider, :string, default: "elevenlabs"
      add :provider_voice_id, :string
      add :sample_urls, {:array, :string}, default: []
      add :sample_count, :integer, default: 0
      add :total_duration_seconds, :integer, default: 0
      add :error_message, :text
      add :settings, :map, default: %{}
      timestamps(type: :utc_datetime)
    end

    create index(:voice_clone_jobs, [:organization_id])
    create index(:voice_clone_jobs, [:status])

    # ─── CRM INTEGRATIONS ──────────────────────────────────────────────────────
    create table(:crm_integrations, primary_key: false) do
      add :id, :binary_id, primary_key: true, default: fragment("uuid_generate_v4()")
      add :organization_id, references(:organizations, type: :binary_id), null: false
      add :provider, :string, null: false   # zoho | bitrix24 | salesforce | hubspot
      add :is_active, :boolean, default: true
      add :credentials, :map, default: %{}  # encrypted in practice
      add :settings, :map, default: %{}
      add :last_sync_at, :utc_datetime
      add :sync_status, :string, default: "idle"
      timestamps(type: :utc_datetime)
    end

    create index(:crm_integrations, [:organization_id])
    create unique_index(:crm_integrations, [:organization_id, :provider])

    # ─── WEBHOOKS ──────────────────────────────────────────────────────────────
    create table(:webhook_endpoints, primary_key: false) do
      add :id, :binary_id, primary_key: true, default: fragment("uuid_generate_v4()")
      add :organization_id, references(:organizations, type: :binary_id), null: false
      add :url, :string, null: false
      add :events, {:array, :string}, default: []
      # call.started | call.ended | call.transcribed | contact.created
      add :secret, :string
      add :is_active, :boolean, default: true
      add :last_triggered_at, :utc_datetime
      timestamps(type: :utc_datetime)
    end

    create index(:webhook_endpoints, [:organization_id])

    # ─── API KEYS ──────────────────────────────────────────────────────────────
    create table(:api_keys, primary_key: false) do
      add :id, :binary_id, primary_key: true, default: fragment("uuid_generate_v4()")
      add :organization_id, references(:organizations, type: :binary_id), null: false
      add :name, :string
      add :key_hash, :string, null: false
      add :key_prefix, :string, null: false   # first 8 chars for display
      add :is_active, :boolean, default: true
      add :last_used_at, :utc_datetime
      add :expires_at, :utc_datetime
      add :permissions, {:array, :string}, default: ["read", "write"]
      timestamps(type: :utc_datetime)
    end

    create index(:api_keys, [:organization_id])
    create unique_index(:api_keys, [:key_hash])
  end
end
