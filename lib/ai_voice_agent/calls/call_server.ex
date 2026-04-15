defmodule AiVoiceAgent.Calls.CallServer do
  @moduledoc """
  A GenServer that manages the lifecycle of a single active call.
  Each call gets its own process, providing isolation and fault-tolerance.
  Maintains conversation state, language context, and AI message history.
  """
  use GenServer, restart: :transient
  require Logger

  alias AiVoiceAgent.{Repo, Calls, Agents}
  alias AiVoiceAgent.Calls.Call
  alias AiVoiceAgent.AI.{ConversationEngine, LanguageDetector}
  alias AiVoiceAgent.Voice.{SpeechSynthesizer, SpeechRecognizer}
  alias Phoenix.PubSub

  @idle_timeout 30_000      # 30s no speech → prompt re-engagement
  @max_silence_ms 10_000    # 10s silence → end call
  @heartbeat_interval 5_000

  # ─── Client API ──────────────────────────────────────────────────────────────

  def start_link(call_id) do
    GenServer.start_link(__MODULE__, call_id, name: via(call_id))
  end

  def via(call_id), do: {:via, Registry, {AiVoiceAgent.CallRegistry, call_id}}

  def handle_speech(call_id, audio_data),
    do: GenServer.cast(via(call_id), {:speech_input, audio_data})

  def handle_dtmf(call_id, digit),
    do: GenServer.cast(via(call_id), {:dtmf, digit})

  def end_call(call_id, reason \\ :normal),
    do: GenServer.cast(via(call_id), {:end_call, reason})

  def get_state(call_id),
    do: GenServer.call(via(call_id), :get_state)

  # ─── Server Callbacks ─────────────────────────────────────────────────────

  @impl true
  def init(call_id) do
    Logger.metadata(call_id: call_id)
    Logger.info("CallServer starting for call #{call_id}")

    call = Calls.get_call!(call_id) |> Repo.preload([:agent, :contact])
    agent = call.agent

    state = %{
      call_id: call_id,
      call: call,
      agent: agent,
      status: :initializing,
      language: call.contact && call.contact.language_preference || agent.default_language,
      messages: build_system_context(agent),
      turn_count: 0,
      started_at: DateTime.utc_now(),
      last_speech_at: DateTime.utc_now(),
      silence_timer: nil,
      idle_timer: nil
    }

    send(self(), :greet)
    schedule_heartbeat()

    {:ok, state}
  end

  @impl true
  def handle_info(:greet, state) do
    greeting = build_greeting(state.agent, state.language)
    {:ok, audio_url} = SpeechSynthesizer.synthesize(greeting, state.agent, state.language)

    broadcast(state.call_id, {:play_audio, audio_url})
    Calls.update_call(state.call, %{status: "in_progress"})

    messages = state.messages ++ [%{role: "assistant", content: greeting}]
    {:noreply, %{state | status: :in_progress, messages: messages}}
  end

  @impl true
  def handle_info(:heartbeat, state) do
    # Check silence timeout
    silence_ms = DateTime.diff(DateTime.utc_now(), state.last_speech_at, :millisecond)

    if silence_ms > @max_silence_ms do
      Logger.info("Call #{state.call_id} ending due to silence")
      GenServer.cast(self(), {:end_call, :silence_timeout})
    end

    schedule_heartbeat()
    {:noreply, state}
  end

  @impl true
  def handle_cast({:speech_input, audio_data}, state) do
    # 1. Transcribe speech
    {:ok, %{text: transcript, language: detected_lang, confidence: conf}} =
      SpeechRecognizer.transcribe(audio_data, state.language)

    Logger.info("Transcribed [#{detected_lang}, #{Float.round(conf, 2)}]: #{transcript}")

    # 2. Store message
    Calls.create_message(%{
      call_id: state.call_id,
      role: "user",
      content: transcript,
      language: detected_lang,
      confidence: conf
    })

    # 3. Detect language switch
    active_lang = if conf > 0.8, do: detected_lang, else: state.language

    # 4. Get AI response
    messages = state.messages ++ [%{role: "user", content: transcript}]
    {:ok, ai_response} = ConversationEngine.respond(messages, state.agent, active_lang)

    # 5. Synthesize response
    {:ok, audio_url} = SpeechSynthesizer.synthesize(ai_response, state.agent, active_lang)

    # 6. Store AI message
    Calls.create_message(%{
      call_id: state.call_id,
      role: "assistant",
      content: ai_response,
      language: active_lang
    })

    # 7. Play response
    broadcast(state.call_id, {:play_audio, audio_url})

    # 8. Check for end-of-call intent
    if ConversationEngine.is_farewell?(ai_response) do
      Process.send_after(self(), :end_after_audio, 3000)
    end

    new_messages = messages ++ [%{role: "assistant", content: ai_response}]
    {:noreply, %{state |
      messages: new_messages,
      language: active_lang,
      turn_count: state.turn_count + 1,
      last_speech_at: DateTime.utc_now()
    }}
  end

  @impl true
  def handle_cast({:dtmf, digit}, state) do
    Logger.info("DTMF received: #{digit} for call #{state.call_id}")
    response = handle_dtmf_input(digit, state)
    {:ok, audio_url} = SpeechSynthesizer.synthesize(response, state.agent, state.language)
    broadcast(state.call_id, {:play_audio, audio_url})
    {:noreply, state}
  end

  @impl true
  def handle_cast({:end_call, reason}, state) do
    Logger.info("Ending call #{state.call_id} reason=#{reason}")
    duration = DateTime.diff(DateTime.utc_now(), state.started_at, :second)

    # Summarize and update call record
    summary_task = Task.async(fn ->
      AiVoiceAgent.AI.CallSummarizer.summarize(state.messages, state.language)
    end)

    summary = Task.await(summary_task, 10_000)

    Calls.update_call(state.call, %{
      status: call_status_from_reason(reason),
      duration_seconds: duration,
      language_detected: state.language,
      summary: summary[:summary],
      sentiment: summary[:sentiment],
      intent: summary[:intent],
      outcome: summary[:outcome],
      ended_at: DateTime.utc_now() |> DateTime.truncate(:second)
    })

    # Async CRM sync
    AiVoiceAgent.Workers.CrmSyncWorker.new(%{call_id: state.call_id})
    |> Oban.insert()

    broadcast(state.call_id, {:call_ended, reason})
    {:stop, :normal, state}
  end

  @impl true
  def handle_info(:end_after_audio, state) do
    GenServer.cast(self(), {:end_call, :completed})
    {:noreply, state}
  end

  # ─── Helpers ─────────────────────────────────────────────────────────────────

  defp build_system_context(agent) do
    system_prompt = """
    #{agent.personality || default_personality()}

    You are a voice assistant for a business. Keep responses conversational and concise (1-3 sentences).
    Respond naturally in the language the user speaks. Supported languages: #{Enum.join(agent.languages, ", ")}.
    Do NOT use markdown, bullet points, or formatting — speak naturally as if in a phone conversation.
    """

    [%{role: "system", content: system_prompt}]
  end

  defp default_personality do
    "You are a friendly, professional AI voice assistant. Be helpful, concise, and empathetic."
  end

  defp build_greeting(agent, language) do
    base = agent.greeting_message || "Hello! How can I help you today?"
    if language == "hi" do
      "नमस्ते! मैं आपकी कैसे सहायता कर सकता हूँ?"
    else
      base
    end
  end

  defp handle_dtmf_input("0", _state), do: "Transferring you to a human agent. Please hold."
  defp handle_dtmf_input("1", _state), do: "You pressed 1. Let me help you with option 1."
  defp handle_dtmf_input("9", _state), do: "You pressed 9. Goodbye!"
  defp handle_dtmf_input(_, _state), do: "I didn't recognize that option. Please try again."

  defp call_status_from_reason(:completed), do: "completed"
  defp call_status_from_reason(:silence_timeout), do: "completed"
  defp call_status_from_reason(:max_duration), do: "completed"
  defp call_status_from_reason(_), do: "failed"

  defp broadcast(call_id, event) do
    PubSub.broadcast(AiVoiceAgent.PubSub, "call:#{call_id}", event)
  end

  defp schedule_heartbeat do
    Process.send_after(self(), :heartbeat, @heartbeat_interval)
  end
end
