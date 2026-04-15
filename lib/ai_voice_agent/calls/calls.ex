defmodule AiVoiceAgent.Calls do
  @moduledoc "Context for managing calls, messages, contacts, and campaigns."
  import Ecto.Query
  alias AiVoiceAgent.Repo
  alias AiVoiceAgent.Calls.{Call, CallMessage, Contact, Campaign}

  # ─── Calls ───────────────────────────────────────────────────────────────────

  def get_call!(id), do: Repo.get!(Call, id)
  def get_call_by_sid(sid), do: Repo.get_by(Call, twilio_call_sid: sid)

  def create_call(attrs) do
    %Call{} |> Call.changeset(attrs) |> Repo.insert()
  end

  def update_call(%Call{} = call, attrs) do
    call |> Call.changeset(attrs) |> Repo.update()
  end

  def list_calls(org_id, opts \\ []) do
    query = Call
    |> where([c], c.organization_id == ^org_id)
    |> order_by([c], desc: c.inserted_at)

    query = if status = opts[:status], do: where(query, [c], c.status == ^status), else: query
    query = if agent_id = opts[:agent_id], do: where(query, [c], c.agent_id == ^agent_id), else: query
    query = if limit = opts[:limit], do: limit(query, ^limit), else: query

    Repo.all(query)
  end

  def create_message(attrs) do
    %CallMessage{} |> CallMessage.changeset(attrs) |> Repo.insert()
  end

  def get_call_messages(call_id) do
    CallMessage
    |> where([m], m.call_id == ^call_id)
    |> order_by([m], asc: m.inserted_at)
    |> Repo.all()
  end

  # ─── Contacts ────────────────────────────────────────────────────────────────

  def get_contact!(id), do: Repo.get!(Contact, id)
  def get_contact_by_phone(org_id, phone), do: Repo.get_by(Contact, organization_id: org_id, phone: phone)

  def upsert_contact(attrs) do
    %Contact{}
    |> Contact.changeset(attrs)
    |> Repo.insert(
      on_conflict: {:replace, [:name, :email, :custom_fields, :tags]},
      conflict_target: [:organization_id, :phone]
    )
  end

  def list_contacts(org_id, opts \\ []) do
    query = Contact
    |> where([c], c.organization_id == ^org_id)
    |> order_by([c], asc: c.name)

    query = if search = opts[:search] do
      where(query, [c], ilike(c.name, ^"%#{search}%") or ilike(c.phone, ^"%#{search}%"))
    else
      query
    end

    Repo.all(query)
  end

  # ─── Campaigns ───────────────────────────────────────────────────────────────

  def get_campaign!(id), do: Repo.get!(Campaign, id)

  def create_campaign(attrs) do
    %Campaign{} |> Campaign.changeset(attrs) |> Repo.insert()
  end

  def update_campaign(%Campaign{} = campaign, attrs) do
    campaign |> Campaign.changeset(attrs) |> Repo.update()
  end

  def list_campaigns(org_id) do
    Campaign
    |> where([c], c.organization_id == ^org_id)
    |> order_by([c], desc: c.inserted_at)
    |> Repo.all()
  end

  def get_ready_campaigns do
    now = DateTime.utc_now()
    Campaign
    |> where([c], c.status == "scheduled" and c.schedule_start <= ^now)
    |> Repo.all()
  end

  # ─── Analytics ───────────────────────────────────────────────────────────────

  def call_stats(org_id, days \\ 30) do
    since = DateTime.utc_now() |> DateTime.add(-days * 86_400, :second)

    Call
    |> where([c], c.organization_id == ^org_id and c.inserted_at >= ^since)
    |> group_by([c], c.status)
    |> select([c], {c.status, count(c.id)})
    |> Repo.all()
    |> Map.new()
  end

  def daily_call_volume(org_id, days \\ 30) do
    since = DateTime.utc_now() |> DateTime.add(-days * 86_400, :second)

    Call
    |> where([c], c.organization_id == ^org_id and c.inserted_at >= ^since)
    |> group_by([c], fragment("date_trunc('day', ?)", c.inserted_at))
    |> order_by([c], asc: fragment("date_trunc('day', ?)", c.inserted_at))
    |> select([c], {fragment("date_trunc('day', ?)", c.inserted_at), count(c.id)})
    |> Repo.all()
  end

  def average_duration(org_id) do
    Call
    |> where([c], c.organization_id == ^org_id and c.status == "completed")
    |> select([c], avg(c.duration_seconds))
    |> Repo.one()
    |> Kernel.||(0)
    |> Float.round(1)
  end
end

defmodule AiVoiceAgent.Calls.Call do
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  @valid_statuses ~w(initiated ringing in_progress completed failed busy no_answer canceled)

  schema "calls" do
    field :twilio_call_sid, :string
    field :direction, :string
    field :status, :string, default: "initiated"
    field :from_number, :string
    field :to_number, :string
    field :language_detected, :string
    field :duration_seconds, :integer
    field :recording_url, :string
    field :transcription, :string
    field :summary, :string
    field :sentiment, :string
    field :intent, :string
    field :outcome, :string
    field :crm_synced, :boolean, default: false
    field :crm_activity_id, :string
    field :metadata, :map, default: %{}
    field :started_at, :utc_datetime
    field :ended_at, :utc_datetime
    belongs_to :organization, AiVoiceAgent.Accounts.Organization
    belongs_to :agent, AiVoiceAgent.Agents.VoiceAgent
    belongs_to :contact, AiVoiceAgent.Calls.Contact
    belongs_to :campaign, AiVoiceAgent.Calls.Campaign
    has_many :messages, AiVoiceAgent.Calls.CallMessage
    timestamps()
  end

  def changeset(call, attrs) do
    call
    |> cast(attrs, [
      :organization_id, :agent_id, :contact_id, :campaign_id,
      :twilio_call_sid, :direction, :status, :from_number, :to_number,
      :language_detected, :duration_seconds, :recording_url, :transcription,
      :summary, :sentiment, :intent, :outcome, :crm_synced, :crm_activity_id,
      :metadata, :started_at, :ended_at
    ])
    |> validate_required([:organization_id, :direction])
    |> validate_inclusion(:direction, ["inbound", "outbound"])
    |> validate_inclusion(:status, @valid_statuses)
  end
end

defmodule AiVoiceAgent.Calls.CallMessage do
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  schema "call_messages" do
    field :role, :string
    field :content, :string
    field :language, :string
    field :confidence, :float
    field :timestamp_ms, :integer
    belongs_to :call, AiVoiceAgent.Calls.Call
    timestamps()
  end

  def changeset(msg, attrs) do
    msg
    |> cast(attrs, [:call_id, :role, :content, :language, :confidence, :timestamp_ms])
    |> validate_required([:call_id, :role, :content])
    |> validate_inclusion(:role, ["user", "assistant", "system"])
  end
end

defmodule AiVoiceAgent.Calls.Contact do
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  schema "contacts" do
    field :name, :string
    field :phone, :string
    field :email, :string
    field :language_preference, :string, default: "en"
    field :tags, {:array, :string}, default: []
    field :custom_fields, :map, default: %{}
    field :crm_id, :string
    field :crm_source, :string
    field :do_not_call, :boolean, default: false
    field :last_contacted_at, :utc_datetime
    belongs_to :organization, AiVoiceAgent.Accounts.Organization
    has_many :calls, AiVoiceAgent.Calls.Call
    timestamps()
  end

  def changeset(contact, attrs) do
    contact
    |> cast(attrs, [
      :organization_id, :name, :phone, :email, :language_preference,
      :tags, :custom_fields, :crm_id, :crm_source, :do_not_call, :last_contacted_at
    ])
    |> validate_required([:organization_id, :phone])
    |> validate_format(:phone, ~r/^\+?[1-9]\d{6,14}$/)
    |> unique_constraint([:organization_id, :phone])
  end
end

defmodule AiVoiceAgent.Calls.Campaign do
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  schema "campaigns" do
    field :name, :string
    field :description, :string
    field :status, :string, default: "draft"
    field :type, :string, default: "outbound"
    field :contact_ids, {:array, :binary_id}, default: []
    field :schedule_start, :utc_datetime
    field :schedule_end, :utc_datetime
    field :call_window_start, :time
    field :call_window_end, :time
    field :timezone, :string, default: "Asia/Kolkata"
    field :max_attempts, :integer, default: 3
    field :retry_interval_minutes, :integer, default: 60
    field :concurrent_calls, :integer, default: 5
    field :settings, :map, default: %{}
    field :stats, :map, default: %{}
    belongs_to :organization, AiVoiceAgent.Accounts.Organization
    belongs_to :agent, AiVoiceAgent.Agents.VoiceAgent
    has_many :calls, AiVoiceAgent.Calls.Call
    timestamps()
  end

  def changeset(campaign, attrs) do
    campaign
    |> cast(attrs, [
      :organization_id, :agent_id, :name, :description, :status, :type,
      :contact_ids, :schedule_start, :schedule_end, :call_window_start,
      :call_window_end, :timezone, :max_attempts, :retry_interval_minutes,
      :concurrent_calls, :settings, :stats
    ])
    |> validate_required([:organization_id, :name])
    |> validate_inclusion(:status, ~w(draft scheduled running paused completed))
    |> validate_number(:concurrent_calls, greater_than: 0, less_than_or_equal_to: 100)
  end
end
