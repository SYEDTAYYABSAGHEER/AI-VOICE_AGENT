defmodule AiVoiceAgent.Services.SpeechToText do
  @moduledoc """
  Multi-provider Speech-to-Text service.
  - Deepgram Nova-2: best for English + code-switching
  - Sarvam AI: optimized for Hindi and Indic languages
  - Azure Speech: fallback with strong Hindi/Indian English support
  """
  require Logger

  @deepgram_url "https://api.deepgram.com/v1/listen"
  @sarvam_url "https://api.sarvam.ai/speech-to-text"

  @doc """
  Transcribe audio buffer. Returns %{text, language, confidence, words}.
  Automatically routes to best provider based on detected language.
  """
  def transcribe(audio_binary, current_language \\ "en-IN") do
    provider = choose_provider(current_language)
    Logger.debug("STT provider: #{provider} for language: #{current_language}")

    case provider do
      :deepgram -> transcribe_deepgram(audio_binary, current_language)
      :sarvam -> transcribe_sarvam(audio_binary, current_language)
      :azure -> transcribe_azure(audio_binary, current_language)
    end
  end

  # ──────────────────────────────────────────────────────────────────────────
  # Deepgram (primary for English + multi-language)
  # ──────────────────────────────────────────────────────────────────────────

  defp transcribe_deepgram(audio, language) do
    config = Application.get_env(:ai_voice_agent, :deepgram)
    api_key = config[:api_key]

    params = %{
      model: "nova-2",
      language: deepgram_language_code(language),
      punctuate: true,
      smart_format: true,
      diarize: false,
      detect_language: true,
      encoding: "mulaw",
      sample_rate: 8000,
      channels: 1
    }

    query = URI.encode_query(params)
    url = "#{@deepgram_url}?#{query}"

    case Req.post(url,
      body: audio,
      headers: [
        {"Authorization", "Token #{api_key}"},
        {"Content-Type", "audio/mulaw"}
      ],
      receive_timeout: 5_000
    ) do
      {:ok, %{status: 200, body: body}} ->
        parse_deepgram_response(body)

      {:ok, %{status: status, body: body}} ->
        Logger.error("Deepgram error #{status}: #{inspect(body)}")
        {:error, "Deepgram STT failed: #{status}"}

      {:error, reason} ->
        Logger.error("Deepgram request failed: #{inspect(reason)}")
        transcribe_azure(audio, language)  # fallback
    end
  end

  defp parse_deepgram_response(%{"results" => %{"channels" => [channel | _]}}) do
    alt = get_in(channel, ["alternatives", Access.at(0)]) || %{}
    text = Map.get(alt, "transcript", "")
    confidence = Map.get(alt, "confidence", 0.0)
    detected = get_in(channel, ["detected_language"]) || nil
    words = Map.get(alt, "words", [])

    if String.trim(text) == "" do
      {:error, :empty_transcript}
    else
      {:ok, %{
        text: text,
        confidence: confidence,
        language: normalize_language_code(detected),
        words: words,
        provider: :deepgram
      }}
    end
  end

  defp parse_deepgram_response(_), do: {:error, :invalid_response}

  # ──────────────────────────────────────────────────────────────────────────
  # Sarvam AI (optimized for Hindi + 10 Indic languages)
  # ──────────────────────────────────────────────────────────────────────────

  defp transcribe_sarvam(audio, language) do
    config = Application.get_env(:ai_voice_agent, :sarvam)
    api_key = config[:api_key]

    # Sarvam expects base64-encoded WAV
    audio_b64 = Base.encode64(audio)

    body = %{
      "audio" => audio_b64,
      "language_code" => sarvam_language_code(language),
      "model" => "saarika:v1",
      "with_timestamps" => false,
      "with_disfluencies" => false
    }

    case Req.post("#{@sarvam_url}",
      json: body,
      headers: [
        {"api-subscription-key", api_key},
        {"Content-Type", "application/json"}
      ],
      receive_timeout: 6_000
    ) do
      {:ok, %{status: 200, body: %{"transcript" => text}}} when text != "" ->
        {:ok, %{
          text: text,
          confidence: 0.9,
          language: language,
          words: [],
          provider: :sarvam
        }}

      {:ok, %{status: 200, body: %{"transcript" => ""}}} ->
        {:error, :empty_transcript}

      {:ok, %{status: status, body: body}} ->
        Logger.error("Sarvam error #{status}: #{inspect(body)}")
        transcribe_deepgram(audio, language)  # fallback to deepgram

      {:error, reason} ->
        Logger.error("Sarvam request failed: #{inspect(reason)}")
        transcribe_deepgram(audio, language)
    end
  end

  # ──────────────────────────────────────────────────────────────────────────
  # Azure Speech (fallback, strong Indian accent support)
  # ──────────────────────────────────────────────────────────────────────────

  defp transcribe_azure(audio, language) do
    config = Application.get_env(:ai_voice_agent, :azure_speech)
    region = config[:region] || "centralindia"
    key = config[:key]

    azure_lang = azure_language_code(language)
    url = "https://#{region}.stt.speech.microsoft.com/speech/recognition/conversation/cognitiveservices/v1?language=#{azure_lang}&format=simple"

    case Req.post(url,
      body: audio,
      headers: [
        {"Ocp-Apim-Subscription-Key", key},
        {"Content-Type", "audio/wav; codecs=audio/pcm; samplerate=8000"}
      ],
      receive_timeout: 6_000
    ) do
      {:ok, %{status: 200, body: %{"RecognitionStatus" => "Success", "DisplayText" => text}}} ->
        {:ok, %{text: text, confidence: 0.85, language: language, words: [], provider: :azure}}

      {:ok, %{status: 200, body: %{"RecognitionStatus" => "NoMatch"}}} ->
        {:error, :empty_transcript}

      {:ok, %{status: status}} ->
        {:error, "Azure STT error: #{status}"}

      {:error, reason} ->
        {:error, reason}
    end
  end

  # ──────────────────────────────────────────────────────────────────────────
  # Language routing & mapping
  # ──────────────────────────────────────────────────────────────────────────

  @indic_languages ~w(hi-IN ta-IN te-IN kn-IN ml-IN mr-IN gu-IN pa-IN bn-IN od-IN)

  defp choose_provider(language) do
    cond do
      language in @indic_languages -> :sarvam
      true -> :deepgram
    end
  end

  defp deepgram_language_code("hi-IN"), do: "hi"
  defp deepgram_language_code("en-IN"), do: "en-IN"
  defp deepgram_language_code("ta-IN"), do: "ta"
  defp deepgram_language_code("te-IN"), do: "te"
  defp deepgram_language_code("kn-IN"), do: "kn"
  defp deepgram_language_code("ml-IN"), do: "ml"
  defp deepgram_language_code("mr-IN"), do: "mr"
  defp deepgram_language_code(lang), do: lang

  defp sarvam_language_code("hi-IN"), do: "hi-IN"
  defp sarvam_language_code("ta-IN"), do: "ta-IN"
  defp sarvam_language_code("te-IN"), do: "te-IN"
  defp sarvam_language_code("kn-IN"), do: "kn-IN"
  defp sarvam_language_code("ml-IN"), do: "ml-IN"
  defp sarvam_language_code("mr-IN"), do: "mr-IN"
  defp sarvam_language_code("gu-IN"), do: "gu-IN"
  defp sarvam_language_code("pa-IN"), do: "pa-IN"
  defp sarvam_language_code("bn-IN"), do: "bn-IN"
  defp sarvam_language_code(lang), do: lang

  defp azure_language_code("hi-IN"), do: "hi-IN"
  defp azure_language_code("en-IN"), do: "en-IN"
  defp azure_language_code(lang), do: lang

  defp normalize_language_code("hi"), do: "hi-IN"
  defp normalize_language_code("en"), do: "en-IN"
  defp normalize_language_code("ta"), do: "ta-IN"
  defp normalize_language_code("te"), do: "te-IN"
  defp normalize_language_code(nil), do: nil
  defp normalize_language_code(lang), do: lang
end
