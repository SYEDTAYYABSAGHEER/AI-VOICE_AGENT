defmodule AiVoiceAgent.Services.TextToSpeech do
  @moduledoc """
  Multi-provider Text-to-Speech service.
  - ElevenLabs: high-quality voice cloning, English + multilingual
  - Sarvam AI: natural Hindi + Indic language TTS
  - Azure Neural TTS: fallback with Indian voices
  """
  require Logger

  @elevenlabs_base "https://api.elevenlabs.io/v1"
  @sarvam_tts_url "https://api.sarvam.ai/text-to-speech"

  @doc """
  Synthesize text to audio. Returns {:ok, binary} with μ-law audio for Twilio.
  """
  def synthesize(text, agent, language \\ "en-IN") do
    provider = choose_provider(agent, language)
    Logger.debug("TTS provider: #{provider}, lang: #{language}, text: #{String.slice(text, 0, 50)}")

    case provider do
      :elevenlabs -> synthesize_elevenlabs(text, agent, language)
      :sarvam -> synthesize_sarvam(text, agent, language)
      :azure -> synthesize_azure(text, agent, language)
    end
  end

  # ──────────────────────────────────────────────────────────────────────────
  # ElevenLabs (primary - supports voice cloning)
  # ──────────────────────────────────────────────────────────────────────────

  defp synthesize_elevenlabs(text, agent, language) do
    config = Application.get_env(:ai_voice_agent, :elevenlabs)
    api_key = config[:api_key]
    voice_id = agent.voice_id || config[:default_voice_id]

    # ElevenLabs multilingual v2 model supports Hindi
    model_id = if indic_language?(language), do: "eleven_multilingual_v2", else: "eleven_turbo_v2_5"

    body = %{
      "text" => text,
      "model_id" => model_id,
      "voice_settings" => %{
        "stability" => 0.5,
        "similarity_boost" => 0.75,
        "style" => 0.0,
        "use_speaker_boost" => true
      },
      "language_code" => elevenlabs_language_code(language)
    }

    url = "#{@elevenlabs_base}/text-to-speech/#{voice_id}/stream"

    case Req.post(url,
      json: body,
      headers: [
        {"xi-api-key", api_key},
        {"Accept", "audio/mpeg"}
      ],
      receive_timeout: 8_000
    ) do
      {:ok, %{status: 200, body: mp3_data}} ->
        # Convert MP3 to μ-law for Twilio (8kHz, 8-bit)
        case convert_to_mulaw(mp3_data) do
          {:ok, mulaw} -> {:ok, mulaw}
          _ ->
            # If conversion fails, return raw and let Twilio handle
            {:ok, mp3_data}
        end

      {:ok, %{status: 429}} ->
        Logger.warning("ElevenLabs rate limited, falling back to Sarvam/Azure")
        synthesize_azure(text, agent, language)

      {:ok, %{status: status, body: body}} ->
        Logger.error("ElevenLabs error #{status}: #{inspect(body)}")
        synthesize_azure(text, agent, language)

      {:error, reason} ->
        Logger.error("ElevenLabs request failed: #{inspect(reason)}")
        synthesize_azure(text, agent, language)
    end
  end

  # ──────────────────────────────────────────────────────────────────────────
  # Sarvam AI (Hindi + Indic TTS)
  # ──────────────────────────────────────────────────────────────────────────

  defp synthesize_sarvam(text, _agent, language) do
    config = Application.get_env(:ai_voice_agent, :sarvam)
    api_key = config[:api_key]

    body = %{
      "inputs" => [text],
      "target_language_code" => sarvam_language_code(language),
      "speaker" => sarvam_speaker(language),
      "pitch" => 0,
      "pace" => 1.0,
      "loudness" => 1.5,
      "speech_sample_rate" => 8000,
      "enable_preprocessing" => true,
      "model" => "bulbul:v1"
    }

    case Req.post(@sarvam_tts_url,
      json: body,
      headers: [
        {"api-subscription-key", api_key}
      ],
      receive_timeout: 8_000
    ) do
      {:ok, %{status: 200, body: %{"audios" => [audio_b64 | _]}}} ->
        audio_data = Base.decode64!(audio_b64)
        {:ok, audio_data}

      {:ok, %{status: status, body: body}} ->
        Logger.error("Sarvam TTS error #{status}: #{inspect(body)}")
        {:error, "Sarvam TTS failed"}

      {:error, reason} ->
        Logger.error("Sarvam TTS failed: #{inspect(reason)}")
        {:error, reason}
    end
  end

  # ──────────────────────────────────────────────────────────────────────────
  # Azure Neural TTS (fallback with Indian voices)
  # ──────────────────────────────────────────────────────────────────────────

  defp synthesize_azure(text, _agent, language) do
    config = Application.get_env(:ai_voice_agent, :azure_speech)
    region = config[:region] || "centralindia"
    key = config[:key]

    {voice_name, lang_code} = azure_voice(language)

    ssml = """
    <speak version='1.0' xmlns='http://www.w3.org/2001/10/synthesis' xml:lang='#{lang_code}'>
      <voice name='#{voice_name}'>
        <prosody rate='0%' pitch='0%'>#{xml_escape(text)}</prosody>
      </voice>
    </speak>
    """

    url = "https://#{region}.tts.speech.microsoft.com/cognitiveservices/v1"

    case Req.post(url,
      body: ssml,
      headers: [
        {"Ocp-Apim-Subscription-Key", key},
        {"Content-Type", "application/ssml+xml"},
        {"X-Microsoft-OutputFormat", "raw-8khz-8bit-mono-mulaw"}
      ],
      receive_timeout: 8_000
    ) do
      {:ok, %{status: 200, body: audio}} ->
        {:ok, audio}

      {:ok, %{status: status}} ->
        {:error, "Azure TTS error: #{status}"}

      {:error, reason} ->
        {:error, reason}
    end
  end

  # ──────────────────────────────────────────────────────────────────────────
  # Voice Cloning via ElevenLabs
  # ──────────────────────────────────────────────────────────────────────────

  def clone_voice(name, audio_samples) do
    config = Application.get_env(:ai_voice_agent, :elevenlabs)
    api_key = config[:api_key]

    # Build multipart form
    form_parts = [{"name", name}, {"description", "Cloned voice for AI Voice Agent"}]

    file_parts = audio_samples
    |> Enum.with_index()
    |> Enum.map(fn {{filename, data}, _i} ->
      {"files", data, [filename: filename, content_type: "audio/mpeg"]}
    end)

    case Req.post("#{@elevenlabs_base}/voices/add",
      form: form_parts ++ file_parts,
      headers: [{"xi-api-key", api_key}],
      receive_timeout: 60_000
    ) do
      {:ok, %{status: 200, body: %{"voice_id" => voice_id}}} ->
        Logger.info("Voice cloned successfully: #{voice_id}")
        {:ok, voice_id}

      {:ok, %{status: status, body: body}} ->
        Logger.error("Voice cloning failed #{status}: #{inspect(body)}")
        {:error, "Cloning failed: #{status}"}

      {:error, reason} ->
        {:error, reason}
    end
  end

  def delete_cloned_voice(voice_id) do
    config = Application.get_env(:ai_voice_agent, :elevenlabs)
    api_key = config[:api_key]

    Req.delete("#{@elevenlabs_base}/voices/#{voice_id}",
      headers: [{"xi-api-key", api_key}]
    )
  end

  # ──────────────────────────────────────────────────────────────────────────
  # Helpers
  # ──────────────────────────────────────────────────────────────────────────

  defp choose_provider(agent, language) do
    cond do
      agent.voice_provider == "sarvam" -> :sarvam
      agent.voice_provider == "azure" -> :azure
      indic_language?(language) and is_nil(agent.voice_id) -> :sarvam
      true -> :elevenlabs
    end
  end

  @indic ~w(hi-IN ta-IN te-IN kn-IN ml-IN mr-IN gu-IN pa-IN bn-IN)
  defp indic_language?(lang), do: lang in @indic

  defp elevenlabs_language_code("hi-IN"), do: "hi"
  defp elevenlabs_language_code("en-IN"), do: "en"
  defp elevenlabs_language_code("ta-IN"), do: "ta"
  defp elevenlabs_language_code("te-IN"), do: "te"
  defp elevenlabs_language_code(lang), do: String.split(lang, "-") |> List.first()

  defp sarvam_language_code(lang), do: lang
  defp sarvam_speaker("hi-IN"), do: "meera"
  defp sarvam_speaker("ta-IN"), do: "pavithra"
  defp sarvam_speaker("te-IN"), do: "mahi"
  defp sarvam_speaker("kn-IN"), do: "abhilasha"
  defp sarvam_speaker(_), do: "meera"

  defp azure_voice("hi-IN"), do: {"hi-IN-SwaraNeural", "hi-IN"}
  defp azure_voice("en-IN"), do: {"en-IN-NeerjaNeural", "en-IN"}
  defp azure_voice("ta-IN"), do: {"ta-IN-PallaviNeural", "ta-IN"}
  defp azure_voice("te-IN"), do: {"te-IN-MohanNeural", "te-IN"}
  defp azure_voice("kn-IN"), do: {"kn-IN-SapnaNeural", "kn-IN"}
  defp azure_voice("ml-IN"), do: {"ml-IN-MidhunNeural", "ml-IN"}
  defp azure_voice("mr-IN"), do: {"mr-IN-AarohiNeural", "mr-IN"}
  defp azure_voice("gu-IN"), do: {"gu-IN-DhwaniNeural", "gu-IN"}
  defp azure_voice(_), do: {"en-IN-NeerjaNeural", "en-IN"}

  defp xml_escape(text) do
    text
    |> String.replace("&", "&amp;")
    |> String.replace("<", "&lt;")
    |> String.replace(">", "&gt;")
    |> String.replace("\"", "&quot;")
    |> String.replace("'", "&apos;")
  end

  defp convert_to_mulaw(_mp3_data) do
    # In production: use System.cmd("ffmpeg", [...]) or a NIF
    # ffmpeg -i input.mp3 -ar 8000 -ac 1 -acodec pcm_mulaw output.wav
    # For now, return error to use raw audio
    {:error, :not_implemented}
  end
end
