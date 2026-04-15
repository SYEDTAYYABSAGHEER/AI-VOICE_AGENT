defmodule AiVoiceAgent.Agents.VoiceAgent do
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  schema "voice_agents" do
    belongs_to :organization, AiVoiceAgent.Accounts.Organization
    has_many :calls, AiVoiceAgent.Calls.Call
    has_many :campaigns, AiVoiceAgent.Campaigns.Campaign

    field :name, :string
    field :description, :string
    field :is_active, :boolean, default: true

    field :voice_provider, :string, default: "elevenlabs"
    field :voice_id, :string
    field :voice_name, :string
    field :is_cloned_voice, :boolean, default: false
    field :cloning_status, :string, default: "none"

    field :primary_language, :string, default: "en-IN"
    field :supported_languages, {:array, :string}, default: ["en-IN", "hi-IN"]
    field :auto_detect_language, :boolean, default: true

    field :llm_provider, :string, default: "openai"
    field :llm_model, :string, default: "gpt-4o"
    field :system_prompt, :string
    field :temperature, :float, default: 0.7
    field :max_tokens, :integer, default: 500

    field :use_case, :string, default: "general"
    field :max_call_duration, :integer, default: 1800
    field :enable_interruption, :boolean, default: true
    field :silence_timeout, :integer, default: 5
    field :greeting_message, :string
    field :farewell_message, :string
    field :fallback_message, :string
    field :conversation_flow, :map, default: %{}

    field :crm_integration, :string
    field :crm_config, :map, default: %{}
    field :stats, :map, default: %{}

    timestamps(type: :utc_datetime)
  end

  @valid_providers ~w(elevenlabs azure sarvam google)
  @valid_use_cases ~w(lead_gen support booking query general)

  def changeset(agent, attrs) do
    agent
    |> cast(attrs, [
      :organization_id, :name, :description, :is_active,
      :voice_provider, :voice_id, :voice_name, :is_cloned_voice, :cloning_status,
      :primary_language, :supported_languages, :auto_detect_language,
      :llm_provider, :llm_model, :system_prompt, :temperature, :max_tokens,
      :use_case, :max_call_duration, :enable_interruption, :silence_timeout,
      :greeting_message, :farewell_message, :fallback_message, :conversation_flow,
      :crm_integration, :crm_config, :stats
    ])
    |> validate_required([:organization_id, :name])
    |> validate_inclusion(:voice_provider, @valid_providers)
    |> validate_inclusion(:use_case, @valid_use_cases)
    |> validate_number(:temperature, greater_than_or_equal_to: 0.0, less_than_or_equal_to: 2.0)
    |> validate_number(:max_tokens, greater_than: 0, less_than_or_equal_to: 4096)
    |> build_system_prompt_if_empty()
  end

  defp build_system_prompt_if_empty(changeset) do
    if get_field(changeset, :system_prompt) in [nil, ""] do
      name = get_field(changeset, :name) || "AI Agent"
      use_case = get_field(changeset, :use_case) || "general"
      prompt = default_prompt(name, use_case)
      put_change(changeset, :system_prompt, prompt)
    else
      changeset
    end
  end

  defp default_prompt(name, "lead_gen") do
    """
    You are #{name}, an AI voice assistant for lead generation.
    Your goal is to qualify leads by understanding their needs, budget, and timeline.
    Be friendly, professional, and conversational. Ask open-ended questions.
    Collect: name, company, requirement, budget range, decision timeline.
    Always speak naturally, as if you're having a real phone conversation.
    If someone asks if you're an AI, be honest but reassure them you're here to help.
    """
  end

  defp default_prompt(name, "support") do
    """
    You are #{name}, a customer support AI voice assistant.
    Help customers resolve their issues efficiently and empathetically.
    Gather issue details, check knowledge base, provide solutions.
    Escalate to human agent if: customer is distressed, technical issue unresolvable,
    or customer explicitly requests human assistance.
    Keep responses concise and clear — this is a phone conversation.
    """
  end

  defp default_prompt(name, "booking") do
    """
    You are #{name}, an appointment booking AI voice assistant.
    Help customers schedule, reschedule, or cancel appointments.
    Collect: preferred date/time, service type, contact details.
    Confirm availability and provide booking confirmation.
    Be clear and methodical — confirm all details before finalizing.
    """
  end

  defp default_prompt(name, _use_case) do
    """
    You are #{name}, an AI voice assistant.
    Be helpful, professional, and conversational.
    Keep responses brief and natural — this is a phone call.
    Listen carefully and respond to what the person actually needs.
    """
  end
end
