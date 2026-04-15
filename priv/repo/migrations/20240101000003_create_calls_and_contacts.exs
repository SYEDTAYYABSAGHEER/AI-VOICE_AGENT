defmodule AiVoiceAgent.Repo.Migrations.CreateCallsAndContacts do
  use Ecto.Migration

  def change do
    create table(:contacts, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :organization_id, references(:organizations, type: :binary_id, on_delete: :delete_all), null: false
      add :name, :string
      add :phone, :string, null: false
      add :email, :string
      add :language_preference, :string, default: "en"
      add :tags, {:array, :string}, default: []
      add :custom_fields, :map, default: %{}
      add :crm_id, :string         # ID in external CRM
      add :crm_source, :string     # zoho | bitrix24 | salesforce
      add :do_not_call, :boolean, default: false
      add :last_contacted_at, :utc_datetime
      timestamps()
    end
    create unique_index(:contacts, [:organization_id, :phone])
    create index(:contacts, [:organization_id])

    create table(:calls, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :organization_id, references(:organizations, type: :binary_id, on_delete: :delete_all), null: false
      add :agent_id, references(:voice_agents, type: :binary_id, on_delete: :nilify_all)
      add :contact_id, references(:contacts, type: :binary_id, on_delete: :nilify_all)
      add :campaign_id, :binary_id   # FK set below
      add :twilio_call_sid, :string
      add :direction, :string, null: false  # inbound | outbound
      add :status, :string, default: "initiated"
      # initiated | ringing | in_progress | completed | failed | busy | no_answer | canceled
      add :from_number, :string
      add :to_number, :string
      add :language_detected, :string
      add :duration_seconds, :integer
      add :recording_url, :string
      add :transcription, :text
      add :summary, :text
      add :sentiment, :string
      add :intent, :string
      add :outcome, :string           # appointment_booked | lead_qualified | support_resolved | etc.
      add :crm_synced, :boolean, default: false
      add :crm_activity_id, :string
      add :metadata, :map, default: %{}
      add :started_at, :utc_datetime
      add :ended_at, :utc_datetime
      timestamps()
    end
    create index(:calls, [:organization_id])
    create index(:calls, [:agent_id])
    create index(:calls, [:contact_id])
    create index(:calls, [:twilio_call_sid])
    create index(:calls, [:status])
    create index(:calls, [:inserted_at])

    create table(:call_messages, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :call_id, references(:calls, type: :binary_id, on_delete: :delete_all), null: false
      add :role, :string, null: false   # user | assistant | system
      add :content, :text, null: false
      add :language, :string
      add :confidence, :float
      add :timestamp_ms, :integer
      timestamps()
    end
    create index(:call_messages, [:call_id])

    create table(:campaigns, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :organization_id, references(:organizations, type: :binary_id, on_delete: :delete_all), null: false
      add :agent_id, references(:voice_agents, type: :binary_id, on_delete: :nilify_all)
      add :name, :string, null: false
      add :description, :text
      add :status, :string, default: "draft"  # draft | scheduled | running | paused | completed
      add :type, :string, default: "outbound"
      add :contact_ids, {:array, :binary_id}, default: []
      add :schedule_start, :utc_datetime
      add :schedule_end, :utc_datetime
      add :call_window_start, :time   # e.g., 09:00 local time
      add :call_window_end, :time     # e.g., 18:00 local time
      add :timezone, :string, default: "Asia/Kolkata"
      add :max_attempts, :integer, default: 3
      add :retry_interval_minutes, :integer, default: 60
      add :concurrent_calls, :integer, default: 5
      add :settings, :map, default: %{}
      add :stats, :map, default: %{}
      timestamps()
    end
    create index(:campaigns, [:organization_id])

    # Add campaign FK on calls now that campaigns table exists
    alter table(:calls) do
      modify :campaign_id, references(:campaigns, type: :binary_id, on_delete: :nilify_all)
    end
  end
end
