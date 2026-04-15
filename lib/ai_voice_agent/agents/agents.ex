defmodule AiVoiceAgent.Agents do
  @moduledoc "Context for managing AI Voice Agents."
  import Ecto.Query
  alias AiVoiceAgent.Repo
  alias AiVoiceAgent.Agents.VoiceAgent

  def list_agents(org_id) do
    VoiceAgent
    |> where([a], a.organization_id == ^org_id)
    |> order_by([a], desc: a.inserted_at)
    |> Repo.all()
  end

  def get_agent!(id), do: Repo.get!(VoiceAgent, id)
  def get_agent(id), do: Repo.get(VoiceAgent, id)

  def get_agent_for_org!(org_id, id) do
    VoiceAgent
    |> where([a], a.organization_id == ^org_id and a.id == ^id)
    |> Repo.one!()
  end

  def create_agent(attrs) do
    %VoiceAgent{}
    |> VoiceAgent.changeset(attrs)
    |> Repo.insert()
  end

  def update_agent(%VoiceAgent{} = agent, attrs) do
    agent |> VoiceAgent.changeset(attrs) |> Repo.update()
  end

  def delete_agent(%VoiceAgent{} = agent), do: Repo.delete(agent)

  def list_active_agents(org_id) do
    VoiceAgent
    |> where([a], a.organization_id == ^org_id and a.is_active == true)
    |> Repo.all()
  end
end

defmodule AiVoiceAgent.Agents.VoiceAgent do
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  @supported_languages ~w(en hi bn te mr ta gu kn ml pa ur)

  schema "voice_agents" do
    field :name, :string
    field :description, :text
    field :voice_id, :string
    field :voice_type, :string, default: "preset"
    field :languages, {:array, :string}, default: ["en"]
    field :default_language, :string, default: "en"
    field :personality, :string
    field :greeting_message, :string
    field :fallback_message, :string
    field :max_call_duration, :integer, default: 1800
    field :call_type, :string, default: "both"
    field :is_active, :boolean, default: true
    field :settings, :map, default: %{}
    field :conversation_flow, :map, default: %{}
    belongs_to :organization, AiVoiceAgent.Accounts.Organization
    has_many :calls, AiVoiceAgent.Calls.Call
    timestamps()
  end

  def changeset(agent, attrs) do
    agent
    |> cast(attrs, [
      :name, :description, :voice_id, :voice_type, :languages,
      :default_language, :personality, :greeting_message, :fallback_message,
      :max_call_duration, :call_type, :is_active, :settings,
      :conversation_flow, :organization_id
    ])
    |> validate_required([:name, :organization_id])
    |> validate_inclusion(:call_type, ["inbound", "outbound", "both"])
    |> validate_inclusion(:voice_type, ["preset", "cloned"])
    |> validate_subset(:languages, @supported_languages)
    |> validate_number(:max_call_duration, greater_than: 60, less_than_or_equal_to: 3600)
  end

  def supported_languages, do: @supported_languages

  def language_name(code) do
    %{
      "en" => "English",
      "hi" => "Hindi",
      "bn" => "Bengali",
      "te" => "Telugu",
      "mr" => "Marathi",
      "ta" => "Tamil",
      "gu" => "Gujarati",
      "kn" => "Kannada",
      "ml" => "Malayalam",
      "pa" => "Punjabi",
      "ur" => "Urdu"
    }[code] || code
  end
end
