defmodule AiVoiceAgentWeb.Twilio.VoiceController do
  @moduledoc """
  Handles Twilio voice webhooks.
  Returns TwiML to connect calls to Media Streams for real-time AI processing.
  """
  use AiVoiceAgentWeb, :controller

  require Logger
  alias AiVoiceAgent.{Calls, Agents, Contacts}

  @doc """
  Handles inbound calls to a Twilio phone number.
  Looks up which agent is assigned to this number, creates a call record,
  then connects to Media Streams for real-time AI processing.
  """
  def inbound(conn, params) do
    call_sid = params["CallSid"]
    from = params["From"]
    to = params["To"]

    Logger.info("Inbound call: #{call_sid}, from=#{from}, to=#{to}")

    # Find agent assigned to this number
    agent = Agents.find_agent_by_number(to)

    if is_nil(agent) do
      twiml = hangup_twiml("This number is not configured. Goodbye.")
      conn |> put_resp_content_type("application/xml") |> send_resp(200, twiml)
    else
      # Find or create contact
      contact = Contacts.find_or_create_by_phone(agent.organization_id, from)

      # Create call record
      {:ok, call} = Calls.create_call(%{
        organization_id: agent.organization_id,
        voice_agent_id: agent.id,
        contact_id: contact.id,
        direction: "inbound",
        from_number: from,
        to_number: to,
        twilio_call_sid: call_sid,
        status: "ringing",
        initiated_at: DateTime.utc_now()
      })

      Logger.info("Created call record #{call.id} for inbound call #{call_sid}")

      stream_url = AiVoiceAgentWeb.Endpoint.url() <>
        "/twilio/stream/#{call.id}?agent_id=#{agent.id}"

      twiml = connect_stream_twiml(stream_url, agent)
      conn |> put_resp_content_type("application/xml") |> send_resp(200, twiml)
    end
  end

  @doc """
  Handles Twilio connecting an outbound call we initiated.
  """
  def outbound(conn, params) do
    call_sid = params["CallSid"]
    call_id = params["call_id"]
    agent_id = params["agent_id"]

    Logger.info("Outbound call connected: #{call_sid}, call_id=#{call_id}")

    agent = Agents.get_agent!(agent_id)

    stream_url = AiVoiceAgentWeb.Endpoint.url() <>
      "/twilio/stream/#{call_id}?agent_id=#{agent_id}"

    twiml = connect_stream_twiml(stream_url, agent)
    conn |> put_resp_content_type("application/xml") |> send_resp(200, twiml)
  end

  # ──────────────────────────────────────────────────────────────────────────
  # TwiML Builders
  # ──────────────────────────────────────────────────────────────────────────

  defp connect_stream_twiml(stream_url, agent) do
    # Convert WebSocket URL for Twilio (wss://)
    ws_url = stream_url
    |> String.replace("https://", "wss://")
    |> String.replace("http://", "ws://")

    language = twiml_language(agent.primary_language)
    voice = twiml_voice(agent.primary_language)

    """
    <?xml version="1.0" encoding="UTF-8"?>
    <Response>
      <Connect>
        <Stream url="#{ws_url}" track="inbound_track">
          <Parameter name="agent_id" value="#{agent.id}"/>
        </Stream>
      </Connect>
    </Response>
    """
  end

  defp hangup_twiml(message) do
    """
    <?xml version="1.0" encoding="UTF-8"?>
    <Response>
      <Say voice="Polly.Aditi" language="en-IN">#{message}</Say>
      <Hangup/>
    </Response>
    """
  end

  # Language mapping for Twilio's built-in Say verb (backup)
  defp twiml_language("hi-IN"), do: "hi-IN"
  defp twiml_language("en-IN"), do: "en-IN"
  defp twiml_language("ta-IN"), do: "ta-IN"
  defp twiml_language(_), do: "en-IN"

  defp twiml_voice("hi-IN"), do: "Polly.Aditi"
  defp twiml_voice("en-IN"), do: "Polly.Aditi"
  defp twiml_voice(_), do: "Polly.Aditi"
end

defmodule AiVoiceAgentWeb.Twilio.StatusController do
  @moduledoc "Handles Twilio call status callbacks."
  use AiVoiceAgentWeb, :controller
  require Logger
  alias AiVoiceAgent.{Calls, Workers}

  def update(conn, params) do
    call_sid = params["CallSid"]
    status = params["CallStatus"]
    duration = params["CallDuration"]

    Logger.info("Twilio status update: #{call_sid} → #{status}")

    call = Calls.find_by_twilio_sid(call_sid)

    if call do
      updates = build_updates(status, duration)
      Calls.update_call!(call, updates)

      # Trigger post-call processing when call ends
      if status in ["completed", "failed", "busy", "no-answer", "canceled"] do
        %{"call_id" => call.id}
        |> AiVoiceAgent.Workers.PostCallWorker.new()
        |> Oban.insert()
      end
    end

    conn |> put_resp_content_type("application/xml") |> send_resp(200, "<Response/>")
  end

  defp build_updates("in-progress", _), do: %{status: "in_progress", answered_at: DateTime.utc_now()}
  defp build_updates("completed", duration) do
    dur = if duration, do: String.to_integer(duration), else: 0
    %{status: "completed", ended_at: DateTime.utc_now(), duration_seconds: dur, outcome: "success"}
  end
  defp build_updates("busy", _), do: %{status: "busy", ended_at: DateTime.utc_now(), outcome: "busy"}
  defp build_updates("no-answer", _), do: %{status: "no_answer", ended_at: DateTime.utc_now(), outcome: "no_answer"}
  defp build_updates("failed", _), do: %{status: "failed", ended_at: DateTime.utc_now(), outcome: "failed"}
  defp build_updates("canceled", _), do: %{status: "canceled", ended_at: DateTime.utc_now()}
  defp build_updates(status, _), do: %{status: status}
end

defmodule AiVoiceAgentWeb.Twilio.StreamController do
  @moduledoc "Upgrades HTTP to WebSocket for Twilio Media Streams."
  use AiVoiceAgentWeb, :controller
  require Logger

  def websocket(conn, %{"call_id" => call_id} = params) do
    agent_id = params["agent_id"]
    Logger.info("WebSocket upgrade for call #{call_id}")

    WebSockAdapter.upgrade(conn, AiVoiceAgentWeb.TwilioStreamHandler,
      [call_id: call_id, agent_id: agent_id],
      timeout: 60_000
    )
  end
end

defmodule AiVoiceAgentWeb.Twilio.RecordingController do
  @moduledoc "Handles call recording callbacks from Twilio."
  use AiVoiceAgentWeb, :controller
  alias AiVoiceAgent.Calls

  def callback(conn, params) do
    call_sid = params["CallSid"]
    recording_url = params["RecordingUrl"]
    recording_sid = params["RecordingSid"]

    call = Calls.find_by_twilio_sid(call_sid)
    if call do
      Calls.update_call!(call, %{
        recording_url: recording_url <> ".mp3",
        recording_sid: recording_sid
      })
    end

    conn |> put_resp_content_type("application/xml") |> send_resp(200, "<Response/>")
  end
end
