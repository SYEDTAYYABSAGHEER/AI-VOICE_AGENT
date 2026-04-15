defmodule AiVoiceAgent.Services.TwilioService do
  @moduledoc """
  Twilio API client for initiating outbound calls,
  managing phone numbers, and sending call commands.
  """
  require Logger

  @twilio_base "https://api.twilio.com/2010-04-01"

  def config, do: Application.get_env(:ai_voice_agent, :twilio)

  @doc "Initiate an outbound call via Twilio."
  def initiate_outbound_call(opts) do
    to = Keyword.fetch!(opts, :to)
    agent_id = Keyword.fetch!(opts, :agent_id)
    campaign_id = Keyword.get(opts, :campaign_id)
    campaign_contact_id = Keyword.get(opts, :campaign_contact_id)

    cfg = config()
    account_sid = cfg[:account_sid]
    auth_token = cfg[:auth_token]
    from = cfg[:phone_number]

    # Build the TwiML URL that Twilio will call when the call connects
    callback_url = AiVoiceAgentWeb.Endpoint.url() <>
      "/twilio/voice/outbound?agent_id=#{agent_id}" <>
      (if campaign_id, do: "&campaign_id=#{campaign_id}", else: "") <>
      (if campaign_contact_id, do: "&campaign_contact_id=#{campaign_contact_id}", else: "")

    status_callback_url = AiVoiceAgentWeb.Endpoint.url() <> "/twilio/status"

    body = URI.encode_query(%{
      "To" => to,
      "From" => from,
      "Url" => callback_url,
      "StatusCallback" => status_callback_url,
      "StatusCallbackMethod" => "POST",
      "StatusCallbackEvent" => "initiated ringing answered completed",
      "Record" => "true",
      "RecordingStatusCallback" => AiVoiceAgentWeb.Endpoint.url() <> "/twilio/recording",
      "MachineDetection" => "Enable",    # AMD - detect voicemail
      "MachineDetectionTimeout" => "30",
      "Timeout" => "30"
    })

    url = "#{@twilio_base}/Accounts/#{account_sid}/Calls.json"

    case Req.post(url,
      body: body,
      auth: {account_sid, auth_token},
      headers: [{"Content-Type", "application/x-www-form-urlencoded"}],
      receive_timeout: 15_000
    ) do
      {:ok, %{status: 201, body: %{"sid" => call_sid}}} ->
        Logger.info("Outbound call initiated: #{call_sid} to #{to}")
        {:ok, call_sid}

      {:ok, %{status: status, body: body}} ->
        Logger.error("Twilio call failed #{status}: #{inspect(body)}")
        {:error, "Twilio error: #{status}"}

      {:error, reason} ->
        Logger.error("Twilio request failed: #{inspect(reason)}")
        {:error, reason}
    end
  end

  @doc "End an active call."
  def end_call(twilio_call_sid) do
    cfg = config()
    account_sid = cfg[:account_sid]
    auth_token = cfg[:auth_token]

    url = "#{@twilio_base}/Accounts/#{account_sid}/Calls/#{twilio_call_sid}.json"

    Req.post(url,
      body: URI.encode_query(%{"Status" => "completed"}),
      auth: {account_sid, auth_token},
      headers: [{"Content-Type", "application/x-www-form-urlencoded"}]
    )
  end

  @doc "List available phone numbers for purchase."
  def list_available_numbers(country \\ "IN", area_code \\ nil) do
    cfg = config()
    account_sid = cfg[:account_sid]
    auth_token = cfg[:auth_token]

    params = %{"VoiceEnabled" => "true"}
    params = if area_code, do: Map.put(params, "AreaCode", area_code), else: params

    url = "#{@twilio_base}/Accounts/#{account_sid}/AvailablePhoneNumbers/#{country}/Local.json"

    case Req.get(url, params: params, auth: {account_sid, auth_token}) do
      {:ok, %{status: 200, body: %{"available_phone_numbers" => numbers}}} -> {:ok, numbers}
      {:ok, %{status: status, body: body}} -> {:error, "#{status}: #{inspect(body)}"}
      {:error, reason} -> {:error, reason}
    end
  end

  @doc "Purchase a phone number."
  def purchase_phone_number(phone_number) do
    cfg = config()
    account_sid = cfg[:account_sid]
    auth_token = cfg[:auth_token]

    voice_url = AiVoiceAgentWeb.Endpoint.url() <> "/twilio/voice/inbound"
    status_url = AiVoiceAgentWeb.Endpoint.url() <> "/twilio/status"

    body = URI.encode_query(%{
      "PhoneNumber" => phone_number,
      "VoiceUrl" => voice_url,
      "VoiceMethod" => "POST",
      "StatusCallback" => status_url
    })

    url = "#{@twilio_base}/Accounts/#{account_sid}/IncomingPhoneNumbers.json"

    case Req.post(url,
      body: body,
      auth: {account_sid, auth_token},
      headers: [{"Content-Type", "application/x-www-form-urlencoded"}]
    ) do
      {:ok, %{status: 201, body: number}} -> {:ok, number}
      {:ok, %{status: status, body: body}} -> {:error, "#{status}: #{inspect(body)}"}
      {:error, reason} -> {:error, reason}
    end
  end

  @doc "Verify Twilio request signature."
  def verify_signature(url, params, signature, auth_token) do
    sorted = params |> Enum.sort_by(fn {k, _} -> k end) |> Enum.map_join("", fn {k, v} -> "#{k}#{v}" end)
    data = url <> sorted
    expected = :crypto.mac(:hmac, :sha, auth_token, data) |> Base.encode64()
    Plug.Crypto.secure_compare(expected, signature)
  end
end
