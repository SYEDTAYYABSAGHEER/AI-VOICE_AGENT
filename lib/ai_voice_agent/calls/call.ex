defmodule AiVoiceAgent.Calls.Call do
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  schema "calls" do
    belongs_to :organization, AiVoiceAgent.Accounts.Organization
    belongs_to :voice_agent, AiVoiceAgent.Agents.VoiceAgent
    belongs_to :campaign, AiVoiceAgent.Campaigns.Campaign
    belongs_to :contact, AiVoiceAgent.Contacts.Contact
    has_one :transcript, AiVoiceAgent.Calls.Transcript

    field :twilio_call_sid, :string
    field :twilio_stream_sid, :string
    field :direction, :string
    field :from_number, :string
    field :to_number, :string
    field :status, :string, default: "initiated"

    field :initiated_at, :utc_datetime
    field :answered_at, :utc_datetime
    field :ended_at, :utc_datetime
    field :duration_seconds, :integer, default: 0
    field :billable_duration, :integer, default: 0

    field :detected_language, :string
    field :language_confidence, :float

    field :llm_tokens_used, :integer, default: 0
    field :stt_duration_ms, :integer, default: 0
    field :tts_chars_synthesized, :integer, default: 0

    field :outcome, :string
    field :sentiment, :string
    field :summary, :string
    field :crm_synced, :boolean, default: false
    field :crm_sync_at, :utc_datetime
    field :crm_record_id, :string

    field :recording_url, :string
    field :recording_sid, :string
    field :cost_usd, :float, default: 0.0

    timestamps(type: :utc_datetime)
  end

  @valid_statuses ~w(initiated ringing in_progress completed failed busy no_answer canceled)
  @valid_directions ~w(inbound outbound)
  @valid_outcomes ~w(success failed voicemail busy transferred no_answer)
  @valid_sentiments ~w(positive neutral negative)

  def changeset(call, attrs) do
    call
    |> cast(attrs, [
      :organization_id, :voice_agent_id, :campaign_id, :contact_id,
      :twilio_call_sid, :twilio_stream_sid, :direction, :from_number, :to_number,
      :status, :initiated_at, :answered_at, :ended_at, :duration_seconds,
      :billable_duration, :detected_language, :language_confidence,
      :llm_tokens_used, :stt_duration_ms, :tts_chars_synthesized,
      :outcome, :sentiment, :summary, :crm_synced, :crm_sync_at, :crm_record_id,
      :recording_url, :recording_sid, :cost_usd
    ])
    |> validate_required([:organization_id, :direction])
    |> validate_inclusion(:status, @valid_statuses)
    |> validate_inclusion(:direction, @valid_directions)
    |> validate_inclusion(:outcome, @valid_outcomes ++ [nil])
    |> validate_inclusion(:sentiment, @valid_sentiments ++ [nil])
  end

  def status_changeset(call, status) do
    changes = %{status: status}
    changes = if status == "in_progress", do: Map.put(changes, :answered_at, DateTime.utc_now()), else: changes
    changes = if status in ~w(completed failed busy no_answer canceled), do: Map.put(changes, :ended_at, DateTime.utc_now()), else: changes

    changes = if call.answered_at && Map.has_key?(changes, :ended_at) do
      duration = DateTime.diff(changes.ended_at, call.answered_at)
      Map.put(changes, :duration_seconds, max(duration, 0))
    else
      changes
    end

    cast(call, changes, Map.keys(changes))
  end
end
