defmodule AiVoiceAgent.Repo.Migrations.CreateAgents do
  use Ecto.Migration

  def change do
    create table(:voice_agents, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :organization_id, references(:organizations, type: :binary_id, on_delete: :delete_all), null: false
      add :name, :string, null: false
      add :description, :text
      add :voice_id, :string          # ElevenLabs voice ID or cloned voice ID
      add :voice_type, :string, default: "preset"  # preset | cloned
      add :languages, {:array, :string}, default: ["en"]
      add :default_language, :string, default: "en"
      add :personality, :text         # System prompt / personality definition
      add :greeting_message, :text
      add :fallback_message, :text
      add :max_call_duration, :integer, default: 1800  # seconds
      add :call_type, :string, default: "both"  # inbound | outbound | both
      add :is_active, :boolean, default: true
      add :settings, :map, default: %{}
      add :conversation_flow, :map, default: %{}  # structured conversation tree
      timestamps()
    end
    create index(:voice_agents, [:organization_id])

    create table(:voice_clones, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :organization_id, references(:organizations, type: :binary_id, on_delete: :delete_all), null: false
      add :name, :string, null: false
      add :elevenlabs_voice_id, :string
      add :status, :string, default: "pending"  # pending | processing | ready | failed
      add :sample_urls, {:array, :string}, default: []
      add :sample_duration_seconds, :float
      add :error_message, :text
      add :metadata, :map, default: %{}
      timestamps()
    end
    create index(:voice_clones, [:organization_id])
  end
end
