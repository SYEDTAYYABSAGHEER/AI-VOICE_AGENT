defmodule AiVoiceAgent.Workers.PostCallWorker do
  @moduledoc """
  Oban background job: runs after every call completes.
  - Generates call summary via LLM
  - Detects sentiment
  - Syncs to CRM
  - Fires webhooks
  - Updates analytics
  """
  use Oban.Worker, queue: :calls, max_attempts: 3

  require Logger
  alias AiVoiceAgent.{Calls, Agents, Contacts, Repo}
  alias AiVoiceAgent.Services.LLMService
  alias AiVoiceAgent.Integrations.{CrmService, WebhookService}
  alias AiVoiceAgent.Analytics

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"call_id" => call_id}}) do
    Logger.info("PostCallWorker running for call #{call_id}")

    call = Calls.get_call_with_transcript!(call_id)
    agent = Agents.get_agent!(call.voice_agent_id)
    contact = if call.contact_id, do: Contacts.get_contact(call.contact_id), else: nil

    with {:ok, call} <- generate_summary(call, agent),
         {:ok, call} <- detect_sentiment(call),
         _ <- sync_crm(call, agent, contact),
         _ <- fire_webhooks(call, agent),
         _ <- update_analytics(call, agent) do

      Logger.info("PostCallWorker completed for call #{call_id}")
      :ok
    else
      {:error, reason} ->
        Logger.error("PostCallWorker failed for call #{call_id}: #{inspect(reason)}")
        {:error, reason}
    end
  end

  defp generate_summary(call, agent) do
    transcript = call.transcript

    if is_nil(transcript) or transcript.messages == [] do
      {:ok, call}
    else
      messages_text = transcript.messages
      |> Enum.map(fn m -> "#{String.upcase(m["role"])}: #{m["content"]}" end)
      |> Enum.join("\n")

      prompt = [
        %{role: "system", content: "You are a call analyst. Generate a concise 2-3 sentence summary of this phone call transcript. Include: purpose, outcome, any key information collected. Be factual and brief."},
        %{role: "user", content: messages_text}
      ]

      case LLMService.complete(prompt, %{llm_provider: agent.llm_provider, llm_model: agent.llm_model, temperature: 0.3, max_tokens: 200}) do
        {:ok, %{content: summary}} ->
          {:ok, Calls.update_call!(call, %{summary: summary})}
        _ ->
          {:ok, call}
      end
    end
  end

  defp detect_sentiment(call) do
    transcript = call.transcript

    if is_nil(transcript) or transcript.messages == [] or not is_nil(call.sentiment) do
      {:ok, call}
    else
      messages_text = transcript.messages
      |> Enum.filter(&(&1["role"] == "user"))
      |> Enum.map(& &1["content"])
      |> Enum.join(" ")

      # Simple sentiment detection
      sentiment = cond do
        String.match?(messages_text, ~r/thank|great|excellent|happy|good|nice|perfect|wonderful/i) -> "positive"
        String.match?(messages_text, ~r/angry|frustrated|upset|terrible|bad|worst|complaint/i) -> "negative"
        true -> "neutral"
      end

      {:ok, Calls.update_call!(call, %{sentiment: sentiment})}
    end
  end

  defp sync_crm(call, agent, contact) do
    if agent.crm_integration && contact do
      case CrmService.sync_call(call, agent, contact) do
        {:ok, result} ->
          crm_record_id = result[:lead_id] || result[:contact_id]
          Calls.update_call!(call, %{crm_synced: true, crm_sync_at: DateTime.utc_now(), crm_record_id: crm_record_id})
        {:error, reason} ->
          Logger.error("CRM sync failed: #{inspect(reason)}")
      end
    end
  end

  defp fire_webhooks(call, agent) do
    WebhookService.dispatch(agent.organization_id, "call.ended", %{
      call_id: call.id,
      direction: call.direction,
      duration: call.duration_seconds,
      outcome: call.outcome,
      sentiment: call.sentiment,
      summary: call.summary,
      from: call.from_number,
      to: call.to_number,
      agent_id: call.voice_agent_id
    })
  end

  defp update_analytics(call, agent) do
    Analytics.record_call_completed(call, agent)
  end
end

defmodule AiVoiceAgent.Workers.OutboundCallWorker do
  @moduledoc """
  Oban worker: dials a single outbound call for a campaign.
  Manages retry logic, call windows, and concurrency limits.
  """
  use Oban.Worker, queue: :campaigns, max_attempts: 1

  require Logger
  alias AiVoiceAgent.{Campaigns, Calls, Contacts}
  alias AiVoiceAgent.Services.TwilioService

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"campaign_contact_id" => cc_id}}) do
    cc = Campaigns.get_campaign_contact!(cc_id)
    campaign = Campaigns.get_campaign!(cc.campaign_id)
    contact = Contacts.get_contact!(cc.contact_id)

    Logger.info("Dialing #{contact.phone} for campaign #{campaign.id}")

    if contact.do_not_call do
      Campaigns.update_campaign_contact(cc, %{status: "skipped"})
      :ok
    else
      case TwilioService.initiate_outbound_call(
        to: contact.phone,
        campaign_id: campaign.id,
        campaign_contact_id: cc_id,
        agent_id: campaign.voice_agent_id
      ) do
        {:ok, call_sid} ->
          {:ok, call} = Calls.create_call(%{
            organization_id: campaign.organization_id,
            voice_agent_id: campaign.voice_agent_id,
            campaign_id: campaign.id,
            contact_id: contact.id,
            direction: "outbound",
            from_number: campaign.from_number || Application.get_env(:ai_voice_agent, :twilio)[:phone_number],
            to_number: contact.phone,
            twilio_call_sid: call_sid,
            status: "ringing",
            initiated_at: DateTime.utc_now()
          })

          Campaigns.update_campaign_contact(cc, %{
            status: "dialing",
            attempt_count: cc.attempt_count + 1,
            last_attempted_at: DateTime.utc_now(),
            call_id: call.id
          })

          :ok

        {:error, reason} ->
          Logger.error("Outbound call failed: #{inspect(reason)}")
          Campaigns.update_campaign_contact(cc, %{status: "failed", attempt_count: cc.attempt_count + 1})
          {:error, reason}
      end
    end
  end
end

defmodule AiVoiceAgent.Workers.VoiceCloneWorker do
  @moduledoc """
  Oban worker: processes voice cloning requests via ElevenLabs.
  """
  use Oban.Worker, queue: :voice_cloning, max_attempts: 2

  require Logger
  alias AiVoiceAgent.Services.TextToSpeech
  alias AiVoiceAgent.Agents

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"clone_job_id" => job_id}}) do
    job = Agents.get_voice_clone_job!(job_id)

    Logger.info("Processing voice clone job #{job_id}: #{job.name}")

    # Download audio samples
    samples = job.sample_urls
    |> Enum.map(fn url ->
      case Req.get(url) do
        {:ok, %{status: 200, body: data}} ->
          filename = Path.basename(URI.parse(url).path)
          {filename, data}
        _ -> nil
      end
    end)
    |> Enum.filter(&(!is_nil(&1)))

    if length(samples) < 1 do
      Agents.update_voice_clone_job(job, %{status: "failed", error_message: "No valid audio samples"})
      {:error, "No valid audio samples"}
    else
      Agents.update_voice_clone_job(job, %{status: "processing"})

      case TextToSpeech.clone_voice(job.name, samples) do
        {:ok, voice_id} ->
          Agents.update_voice_clone_job(job, %{status: "ready", provider_voice_id: voice_id})

          # Update the agent's voice_id if linked
          if job.voice_agent_id do
            Agents.update_agent(Agents.get_agent!(job.voice_agent_id), %{
              voice_id: voice_id,
              is_cloned_voice: true,
              cloning_status: "ready"
            })
          end

          Logger.info("Voice cloning successful: #{voice_id}")
          :ok

        {:error, reason} ->
          Agents.update_voice_clone_job(job, %{status: "failed", error_message: inspect(reason)})
          {:error, reason}
      end
    end
  end
end

defmodule AiVoiceAgent.Workers.CrmSyncWorker do
  @moduledoc "Periodic CRM contact sync (pulls contacts from CRM into our DB)."
  use Oban.Worker, queue: :crm_sync, max_attempts: 3

  require Logger
  alias AiVoiceAgent.{Contacts, Repo}

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"integration_id" => integration_id}}) do
    Logger.info("CRM sync job for integration #{integration_id}")
    # Implementation depends on CRM provider
    # Fetches contacts and upserts into contacts table
    :ok
  end
end
