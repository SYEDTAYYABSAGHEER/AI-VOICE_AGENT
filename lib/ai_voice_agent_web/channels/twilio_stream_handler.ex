defmodule AiVoiceAgentWeb.TwilioStreamHandler do
  @moduledoc """
  WebSocket handler for Twilio Media Streams.
  Receives raw audio from Twilio, forwards to CallSession GenServer,
  and sends synthesized audio back.

  Protocol: Twilio sends JSON messages over WebSocket:
    - connected: stream established
    - start: stream metadata
    - media: base64-encoded μ-law audio chunk
    - stop: call ended

  See: https://www.twilio.com/docs/voice/media-streams
  """
  @behaviour WebSock

  require Logger

  alias AiVoiceAgent.Calls.CallSession
  alias AiVoiceAgent.Calls

  @impl true
  def init(options) do
    call_id = Keyword.get(options, :call_id)
    agent_id = Keyword.get(options, :agent_id)

    Logger.metadata(call_id: call_id)
    Logger.info("Twilio Media Stream WebSocket opened, call_id=#{call_id}")

    state = %{
      call_id: call_id,
      agent_id: agent_id,
      stream_sid: nil,
      call_sid: nil,
      connected: false
    }

    {:ok, state}
  end

  @impl true
  def handle_in({text, opcode: :text}, state) do
    case Jason.decode(text) do
      {:ok, message} -> handle_twilio_message(message, state)
      {:error, _} ->
        Logger.warning("Invalid JSON from Twilio: #{String.slice(text, 0, 100)}")
        {:ok, state}
    end
  end

  @impl true
  def handle_info({:send_audio, audio_data}, state) when is_binary(audio_data) do
    # Send audio back to Twilio as base64-encoded media message
    payload = Jason.encode!(%{
      "event" => "media",
      "streamSid" => state.stream_sid,
      "media" => %{
        "payload" => Base.encode64(audio_data)
      }
    })

    {:push, [{:text, payload}], state}
  end

  def handle_info({:clear_audio, _}, state) do
    # Clear Twilio's audio buffer (interruption)
    payload = Jason.encode!(%{
      "event" => "clear",
      "streamSid" => state.stream_sid
    })
    {:push, [{:text, payload}], state}
  end

  def handle_info(_, state), do: {:ok, state}

  @impl true
  def terminate(reason, state) do
    Logger.info("Twilio stream closed: #{inspect(reason)}, call_id=#{state.call_id}")

    if state.call_id do
      CallSession.end_call(state.call_id, :stream_closed)
      Calls.update_call_status(state.call_id, "completed")
    end

    :ok
  end

  # ──────────────────────────────────────────────────────────────────────────
  # Twilio message handlers
  # ──────────────────────────────────────────────────────────────────────────

  defp handle_twilio_message(%{"event" => "connected"}, state) do
    Logger.info("Twilio Media Stream connected")
    {:ok, %{state | connected: true}}
  end

  defp handle_twilio_message(%{"event" => "start", "start" => start_data, "streamSid" => stream_sid}, state) do
    call_sid = start_data["callSid"]
    Logger.info("Media stream started: stream_sid=#{stream_sid}, call_sid=#{call_sid}")

    # Register this WebSocket PID with the CallSession
    case Registry.lookup(AiVoiceAgent.CallRegistry, state.call_id) do
      [{pid, _}] ->
        # Update session with stream info
        send(pid, {:stream_connected, stream_sid, self()})

      [] ->
        # Start a new CallSession if not already running
        case AiVoiceAgent.Calls.CallSupervisor.start_call_session(
          call_id: state.call_id,
          agent_id: state.agent_id,
          ws_pid: self()
        ) do
          {:ok, _} -> :ok
          {:error, reason} -> Logger.error("Failed to start CallSession: #{inspect(reason)}")
        end
    end

    Calls.update_call_status(state.call_id, "in_progress", %{
      twilio_stream_sid: stream_sid,
      twilio_call_sid: call_sid,
      answered_at: DateTime.utc_now()
    })

    {:ok, %{state | stream_sid: stream_sid, call_sid: call_sid}}
  end

  defp handle_twilio_message(%{"event" => "media", "media" => %{"payload" => payload}}, state) do
    # Decode base64 μ-law audio chunk from Twilio
    case Base.decode64(payload) do
      {:ok, audio_chunk} ->
        CallSession.push_audio(state.call_id, audio_chunk)
        {:ok, state}

      :error ->
        Logger.warning("Failed to decode audio payload")
        {:ok, state}
    end
  end

  defp handle_twilio_message(%{"event" => "stop", "stop" => stop_data}, state) do
    Logger.info("Twilio stream stopped: #{inspect(stop_data)}")
    CallSession.end_call(state.call_id, :twilio_stop)
    {:stop, :normal, state}
  end

  defp handle_twilio_message(%{"event" => event}, state) do
    Logger.debug("Unhandled Twilio event: #{event}")
    {:ok, state}
  end

  defp handle_twilio_message(_, state), do: {:ok, state}
end
