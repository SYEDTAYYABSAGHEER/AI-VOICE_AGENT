defmodule AiVoiceAgent.Calls.CallSession do
  @moduledoc """
  A GenServer that manages the state of a single active phone call.
  Handles:
  - Real-time audio streaming (Twilio Media Streams)
  - STT → LLM → TTS pipeline
  - Conversation memory/context
  - Language detection and switching
  - Call recording
  """
  use GenServer, restart: :temporary
  require Logger

  alias AiVoiceAgent.Calls
  alias AiVoiceAgent.Services.{SpeechToText, TextToSpeech, LLMService, LanguageDetector}
  alias AiVoiceAgent.Agents
  alias Phoenix.PubSub

  @silence_check_interval 1_000    # ms
  @max_buffer_size 32_000          # ~2s of audio at 8kHz μ-law
  @pipeline_timeout 8_000          # ms before giving up on LLM response

  # ──────────────────────────────────────────────────────────────────────────
  # Client API
  # ──────────────────────────────────────────────────────────────────────────

  def start_link(opts) do
    call_id = Keyword.fetch!(opts, :call_id)
    GenServer.start_link(__MODULE__, opts, name: via(call_id))
  end

  def via(call_id), do: {:via, Registry, {AiVoiceAgent.CallRegistry, call_id}}

  def push_audio(call_id, audio_chunk),
    do: GenServer.cast(via(call_id), {:audio_chunk, audio_chunk})

  def stream_connected(call_id, stream_sid),
    do: GenServer.cast(via(call_id), {:stream_connected, stream_sid})

  def get_state(call_id),
    do: GenServer.call(via(call_id), :get_state)

  def end_call(call_id, reason \\ :normal),
    do: GenServer.cast(via(call_id), {:end_call, reason})

  # ──────────────────────────────────────────────────────────────────────────
  # Callbacks
  # ──────────────────────────────────────────────────────────────────────────

  @impl true
  def init(opts) do
    call_id = Keyword.fetch!(opts, :call_id)
    agent_id = Keyword.fetch!(opts, :agent_id)
    ws_pid = Keyword.get(opts, :ws_pid)

    Logger.metadata(call_id: call_id)
    Logger.info("CallSession started for call #{call_id}")

    # Load agent config
    agent = Agents.get_agent!(agent_id)

    state = %{
      call_id: call_id,
      agent_id: agent_id,
      agent: agent,
      ws_pid: ws_pid,
      stream_sid: nil,
      status: :initializing,

      # Audio
      audio_buffer: <<>>,
      is_speaking: false,
      last_speech_at: nil,
      silence_ms: 0,

      # Language
      current_language: agent.primary_language,
      detected_language: nil,

      # Conversation memory
      messages: [
        %{
          role: "system",
          content: agent.system_prompt
        }
      ],
      turn_count: 0,

      # Timing
      started_at: DateTime.utc_now(),
      last_activity_at: DateTime.utc_now(),

      # Metrics
      llm_tokens_used: 0,
      stt_duration_ms: 0,
      tts_chars: 0,

      # Pipeline state
      pipeline_task: nil,
      is_processing: false
    }

    # Schedule silence checker
    Process.send_after(self(), :check_silence, @silence_check_interval)

    # Send greeting after short delay
    Process.send_after(self(), :send_greeting, 1_000)

    {:ok, state}
  end

  @impl true
  def handle_cast({:stream_connected, stream_sid}, state) do
    Logger.info("Media stream connected: #{stream_sid}")
    {:noreply, %{state | stream_sid: stream_sid, status: :connected}}
  end

  @impl true
  def handle_cast({:audio_chunk, chunk}, %{is_processing: true} = state) do
    # Drop audio while pipeline is running (prevents double-processing)
    {:noreply, state}
  end

  def handle_cast({:audio_chunk, chunk}, state) do
    # Accumulate audio in buffer
    buffer = state.audio_buffer <> chunk

    # VAD (Voice Activity Detection) - simple energy-based
    if audio_has_speech?(chunk) do
      state = %{state |
        audio_buffer: buffer,
        is_speaking: true,
        last_speech_at: System.monotonic_time(:millisecond),
        last_activity_at: DateTime.utc_now(),
        silence_ms: 0
      }
      {:noreply, state}
    else
      state = %{state | audio_buffer: buffer}
      silence_ms = state.silence_ms + 20  # each chunk ≈ 20ms

      if state.is_speaking and silence_ms >= agent_silence_timeout(state.agent) do
        # User stopped speaking — process what we have
        send(self(), :process_audio_buffer)
        {:noreply, %{state | is_speaking: false, silence_ms: silence_ms}}
      else
        {:noreply, %{state | silence_ms: silence_ms}}
      end
    end
  end

  @impl true
  def handle_cast({:end_call, reason}, state) do
    Logger.info("Ending call #{state.call_id}, reason: #{reason}")
    broadcast_event(state.call_id, :call_ended, %{reason: reason})
    {:stop, :normal, state}
  end

  @impl true
  def handle_info(:send_greeting, state) do
    greeting = state.agent.greeting_message || "Hello! How can I help you today?"
    Task.start(fn -> synthesize_and_send(state, greeting) end)
    {:noreply, state}
  end

  @impl true
  def handle_info(:process_audio_buffer, state) do
    if byte_size(state.audio_buffer) < 1_600 do
      # Too short, ignore
      {:noreply, %{state | audio_buffer: <<>>}}
    else
      buffer = state.audio_buffer
      task = Task.async(fn -> run_pipeline(state, buffer) end)
      {:noreply, %{state | audio_buffer: <<>>, is_processing: true, pipeline_task: task}}
    end
  end

  @impl true
  def handle_info({ref, result}, %{pipeline_task: %{ref: ref}} = state)
      when is_reference(ref) do
    Process.demonitor(ref, [:flush])

    case result do
      {:ok, pipeline_result} ->
        state = apply_pipeline_result(state, pipeline_result)
        {:noreply, %{state | is_processing: false, pipeline_task: nil}}

      {:error, reason} ->
        Logger.error("Pipeline failed: #{inspect(reason)}")
        fallback = state.agent.fallback_message || "I'm sorry, could you repeat that?"
        Task.start(fn -> synthesize_and_send(state, fallback) end)
        {:noreply, %{state | is_processing: false, pipeline_task: nil}}
    end
  end

  def handle_info({:DOWN, ref, :process, _, reason}, %{pipeline_task: %{ref: ref}} = state) do
    Logger.error("Pipeline task crashed: #{inspect(reason)}")
    {:noreply, %{state | is_processing: false, pipeline_task: nil}}
  end

  @impl true
  def handle_info(:check_silence, state) do
    # Check for max call duration
    duration = DateTime.diff(DateTime.utc_now(), state.started_at)
    if duration >= state.agent.max_call_duration do
      farewell = state.agent.farewell_message || "Thank you for calling. Goodbye!"
      Task.start(fn -> synthesize_and_send(state, farewell) end)
      Process.send_after(self(), {:end_call, :max_duration}, 3_000)
    end

    Process.send_after(self(), :check_silence, @silence_check_interval)
    {:noreply, state}
  end

  def handle_info(_, state), do: {:noreply, state}

  @impl true
  def handle_call(:get_state, _from, state) do
    {:reply, Map.drop(state, [:audio_buffer, :pipeline_task]), state}
  end

  @impl true
  def terminate(reason, state) do
    Logger.info("CallSession #{state.call_id} terminating: #{inspect(reason)}")
    # Persist final conversation to DB
    Calls.finalize_session(state)
    :ok
  end

  # ──────────────────────────────────────────────────────────────────────────
  # Pipeline: STT → Language Detection → LLM → TTS
  # ──────────────────────────────────────────────────────────────────────────

  defp run_pipeline(state, audio_buffer) do
    start = System.monotonic_time(:millisecond)

    # 1. Speech → Text
    with {:ok, stt_result} <- SpeechToText.transcribe(audio_buffer, state.current_language),
         transcript <- stt_result.text,
         _ <- Logger.debug("STT: #{transcript}"),

         # 2. Detect language if auto-detect enabled
         language <- maybe_detect_language(state, transcript, stt_result.language),

         # 3. Build conversation and get LLM response
         messages <- append_user_message(state.messages, transcript),
         {:ok, llm_response} <- LLMService.complete(messages, state.agent),

         ai_text <- llm_response.content,
         _ <- Logger.debug("LLM: #{ai_text}"),

         # 4. TTS — synthesize in detected language
         {:ok, audio_data} <- TextToSpeech.synthesize(ai_text, state.agent, language) do

      elapsed = System.monotonic_time(:millisecond) - start
      Logger.info("Pipeline completed in #{elapsed}ms")

      {:ok, %{
        transcript: transcript,
        ai_text: ai_text,
        audio_data: audio_data,
        language: language,
        tokens_used: llm_response.usage.total_tokens,
        stt_ms: elapsed,
        tts_chars: String.length(ai_text),
        updated_messages: append_assistant_message(messages, ai_text)
      }}
    else
      {:error, reason} -> {:error, reason}
    end
  end

  defp apply_pipeline_result(state, result) do
    # Send audio back to Twilio
    if state.ws_pid do
      send(state.ws_pid, {:send_audio, result.audio_data})
    end

    # Broadcast transcript update to LiveView
    broadcast_event(state.call_id, :transcript_update, %{
      user: result.transcript,
      assistant: result.ai_text,
      language: result.language,
      turn: state.turn_count + 1
    })

    %{state |
      messages: result.updated_messages,
      current_language: result.language || state.current_language,
      detected_language: result.language,
      turn_count: state.turn_count + 1,
      llm_tokens_used: state.llm_tokens_used + (result.tokens_used || 0),
      stt_duration_ms: state.stt_duration_ms + result.stt_ms,
      tts_chars: state.tts_chars + result.tts_chars,
      last_activity_at: DateTime.utc_now()
    }
  end

  # ──────────────────────────────────────────────────────────────────────────
  # Helpers
  # ──────────────────────────────────────────────────────────────────────────

  defp maybe_detect_language(state, text, stt_language) do
    cond do
      not state.agent.auto_detect_language -> state.current_language
      stt_language -> stt_language
      true ->
        case LanguageDetector.detect(text) do
          {:ok, lang} -> lang
          _ -> state.current_language
        end
    end
  end

  defp append_user_message(messages, text) do
    messages ++ [%{role: "user", content: text}]
  end

  defp append_assistant_message(messages, text) do
    messages ++ [%{role: "assistant", content: text}]
  end

  defp synthesize_and_send(state, text) do
    case TextToSpeech.synthesize(text, state.agent, state.current_language) do
      {:ok, audio} ->
        if state.ws_pid, do: send(state.ws_pid, {:send_audio, audio})
      {:error, reason} ->
        Logger.error("TTS failed: #{inspect(reason)}")
    end
  end

  defp audio_has_speech?(chunk) do
    # Simple RMS energy check on μ-law encoded audio
    # In production, replace with WebRTC VAD or Silero VAD
    samples = :binary.bin_to_list(chunk)
    rms = samples |> Enum.map(&abs(&1 - 128)) |> Enum.sum() |> Kernel./(length(samples))
    rms > 8.0
  end

  defp agent_silence_timeout(agent) do
    # milliseconds
    (agent.silence_timeout || 3) * 1_000
  end

  defp broadcast_event(call_id, event, payload) do
    PubSub.broadcast(AiVoiceAgent.PubSub, "call:#{call_id}", {event, payload})
  end
end
