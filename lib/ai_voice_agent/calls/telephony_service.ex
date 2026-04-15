defmodule AiVoiceAgent.Calls.TelephonyService do
  @moduledoc """
  Twilio telephony integration for outbound/inbound call management.
  Generates TwiML responses and handles Twilio webhooks.
  """
  require Logger

  alias AiVoiceAgent.Calls
  alias AiVoiceAgent.Calls.CallSupervisor

  @twilio_cfg Application.compile_env(:ai_voice_agent, :twilio, [])

  # ─── Outbound Calls ───────────────────────────────────────────────────────────

  def initiate_outbound_call(to_number, agent_id, opts \\ []) do
    org_id = opts[:organization_id]
    contact_id = opts[:contact_id]
    campaign_id = opts[:campaign_id]

    # Create DB record
    {:ok, call} = Calls.create_call(%{
      organization_id: org_id,
      agent_id: agent_id,
      contact_id: contact_id,
      campaign_id: campaign_id,
      direction: "outbound",
      status: "initiated",
      from_number: twilio_number(),
      to_number: to_number,
      started_at: DateTime.utc_now() |> DateTime.truncate(:second)
    })

    # Build TwiML connect URL
    webhook_url = "#{webhook_base()}/webhooks/twilio/voice/#{call.id}"

    # Call Twilio API
    case make_twilio_call(to_number, twilio_number(), webhook_url) do
      {:ok, twilio_sid} ->
        Calls.update_call(call, %{twilio_call_sid: twilio_sid, status: "ringing"})
        CallSupervisor.start_call(call.id)
        {:ok, call}
      {:error, reason} ->
        Calls.update_call(call, %{status: "failed"})
        {:error, reason}
    end
  end

  defp make_twilio_call(to, from, url) do
    account_sid = config(:account_sid)
    auth_token = config(:auth_token)
    twilio_url = "https://api.twilio.com/2010-04-01/Accounts/#{account_sid}/Calls.json"

    body = URI.encode_query(%{
      "To" => to,
      "From" => from,
      "Url" => url,
      "StatusCallback" => "#{webhook_base()}/webhooks/twilio/status",
      "StatusCallbackMethod" => "POST",
      "Record" => "true",
      "RecordingStatusCallback" => "#{webhook_base()}/webhooks/twilio/recording"
    })

    case Req.post(twilio_url,
      body: body,
      headers: [{"content-type", "application/x-www-form-urlencoded"}],
      auth: {:basic, account_sid, auth_token}
    ) do
      {:ok, %{status: 201, body: body}} ->
        {:ok, body["sid"]}
      {:ok, %{status: status, body: body}} ->
        Logger.error("Twilio error status=#{status} body=#{inspect(body)}")
        {:error, body["message"] || "Twilio API error"}
      {:error, reason} ->
        {:error, reason}
    end
  end

  # ─── TwiML Generation ────────────────────────────────────────────────────────

  def generate_connect_twiml(call_id) do
    websocket_url = "wss://#{webhook_host()}/ws/call/#{call_id}"

    """
    <?xml version="1.0" encoding="UTF-8"?>
    <Response>
      <Connect>
        <Stream url="#{websocket_url}">
          <Parameter name="call_id" value="#{call_id}"/>
        </Stream>
      </Connect>
    </Response>
    """
  end

  def generate_gather_twiml(call_id, prompt_url) do
    """
    <?xml version="1.0" encoding="UTF-8"?>
    <Response>
      <Play>#{prompt_url}</Play>
      <Gather input="speech dtmf" timeout="5" speechTimeout="auto"
              action="#{webhook_base()}/webhooks/twilio/gather/#{call_id}"
              method="POST" language="hi-IN en-IN" enhanced="true">
      </Gather>
    </Response>
    """
  end

  def generate_hangup_twiml do
    """
    <?xml version="1.0" encoding="UTF-8"?>
    <Response>
      <Hangup/>
    </Response>
    """
  end

  def generate_inbound_twiml(call_id) do
    """
    <?xml version="1.0" encoding="UTF-8"?>
    <Response>
      <Connect>
        <Stream url="wss://#{webhook_host()}/ws/call/#{call_id}">
          <Parameter name="call_id" value="#{call_id}"/>
          <Parameter name="direction" value="inbound"/>
        </Stream>
      </Connect>
    </Response>
    """
  end

  # ─── Helpers ─────────────────────────────────────────────────────────────────

  def hang_up_call(twilio_sid) do
    account_sid = config(:account_sid)
    auth_token = config(:auth_token)
    url = "https://api.twilio.com/2010-04-01/Accounts/#{account_sid}/Calls/#{twilio_sid}.json"

    Req.post(url,
      body: URI.encode_query(%{"Status" => "completed"}),
      headers: [{"content-type", "application/x-www-form-urlencoded"}],
      auth: {:basic, account_sid, auth_token}
    )
  end

  defp config(key), do: Application.get_env(:ai_voice_agent, :twilio, [])[key]
  defp twilio_number, do: config(:phone_number)
  defp webhook_base, do: config(:webhook_base_url)
  defp webhook_host do
    webhook_base()
    |> String.replace("https://", "")
    |> String.replace("http://", "")
  end
end

defmodule AiVoiceAgent.Calls.TelephonyEventHandler do
  @moduledoc "Handles Twilio status callback events."
  use GenServer
  require Logger

  alias AiVoiceAgent.Calls
  alias AiVoiceAgent.Calls.CallSupervisor

  def start_link(_), do: GenServer.start_link(__MODULE__, :ok, name: __MODULE__)
  def init(:ok), do: {:ok, %{}}

  def handle_event(event) do
    GenServer.cast(__MODULE__, {:event, event})
  end

  def handle_cast({:event, %{"CallSid" => sid, "CallStatus" => status} = event}, state) do
    Logger.info("Twilio event sid=#{sid} status=#{status}")

    case Calls.get_call_by_sid(sid) do
      nil ->
        Logger.warn("No call found for SID #{sid}")
      call ->
        process_status_event(call, status, event)
    end

    {:noreply, state}
  end

  defp process_status_event(call, "completed", _event) do
    CallSupervisor.stop_call(call.id)
  end

  defp process_status_event(call, "failed", _event) do
    Calls.update_call(call, %{status: "failed"})
  end

  defp process_status_event(call, "busy", _event) do
    Calls.update_call(call, %{status: "busy"})
  end

  defp process_status_event(call, "no-answer", _event) do
    Calls.update_call(call, %{status: "no_answer"})
  end

  defp process_status_event(_call, _status, _event), do: :ok
end
