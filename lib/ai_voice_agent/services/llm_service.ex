defmodule AiVoiceAgent.Services.LLMService do
  @moduledoc """
  LLM service for AI conversation generation.
  Supports OpenAI GPT-4o (primary) with streaming support.
  Includes prompt compression to manage context window.
  """
  require Logger

  @openai_url "https://api.openai.com/v1/chat/completions"
  @anthropic_url "https://api.anthropic.com/v1/messages"
  @max_history_turns 20  # Keep last N turns to limit context

  @doc """
  Generate a conversational response from the LLM.
  Returns {:ok, %{content, usage}} or {:error, reason}.
  """
  def complete(messages, agent) do
    provider = agent.llm_provider || "openai"
    model = agent.llm_model || "gpt-4o"

    # Compress history if too long
    messages = compress_context(messages, @max_history_turns)

    Logger.debug("LLM call: #{provider}/#{model}, #{length(messages)} messages")
    start = System.monotonic_time(:millisecond)

    result = case provider do
      "anthropic" -> complete_anthropic(messages, agent)
      _ -> complete_openai(messages, agent)
    end

    elapsed = System.monotonic_time(:millisecond) - start
    Logger.debug("LLM completed in #{elapsed}ms")

    result
  end

  # ──────────────────────────────────────────────────────────────────────────
  # OpenAI
  # ──────────────────────────────────────────────────────────────────────────

  defp complete_openai(messages, agent) do
    config = Application.get_env(:ai_voice_agent, :openai)
    api_key = config[:api_key]

    body = %{
      "model" => agent.llm_model || config[:model] || "gpt-4o",
      "messages" => format_messages_openai(messages),
      "temperature" => agent.temperature || 0.7,
      "max_tokens" => agent.max_tokens || 500,
      "stream" => false,
      # Optimize for voice: shorter, natural responses
      "response_format" => %{"type" => "text"}
    }

    case Req.post(@openai_url,
      json: body,
      headers: [
        {"Authorization", "Bearer #{api_key}"},
        {"Content-Type", "application/json"}
      ],
      receive_timeout: 10_000
    ) do
      {:ok, %{status: 200, body: response}} ->
        content = get_in(response, ["choices", Access.at(0), "message", "content"]) || ""
        usage = response["usage"] || %{}

        {:ok, %{
          content: String.trim(content),
          usage: %{
            prompt_tokens: usage["prompt_tokens"] || 0,
            completion_tokens: usage["completion_tokens"] || 0,
            total_tokens: usage["total_tokens"] || 0
          }
        }}

      {:ok, %{status: 429, body: body}} ->
        Logger.error("OpenAI rate limited: #{inspect(body)}")
        {:error, :rate_limited}

      {:ok, %{status: status, body: body}} ->
        Logger.error("OpenAI error #{status}: #{inspect(body)}")
        {:error, "OpenAI error: #{status}"}

      {:error, reason} ->
        Logger.error("OpenAI request failed: #{inspect(reason)}")
        {:error, reason}
    end
  end

  # ──────────────────────────────────────────────────────────────────────────
  # Anthropic Claude
  # ──────────────────────────────────────────────────────────────────────────

  defp complete_anthropic(messages, agent) do
    api_key = System.get_env("ANTHROPIC_API_KEY")

    {system_msg, user_messages} = extract_system_message(messages)

    body = %{
      "model" => agent.llm_model || "claude-3-5-haiku-latest",
      "max_tokens" => agent.max_tokens || 500,
      "system" => system_msg,
      "messages" => format_messages_anthropic(user_messages),
      "temperature" => agent.temperature || 0.7
    }

    case Req.post(@anthropic_url,
      json: body,
      headers: [
        {"x-api-key", api_key},
        {"anthropic-version", "2023-06-01"},
        {"Content-Type", "application/json"}
      ],
      receive_timeout: 10_000
    ) do
      {:ok, %{status: 200, body: response}} ->
        content = get_in(response, ["content", Access.at(0), "text"]) || ""
        usage = response["usage"] || %{}

        {:ok, %{
          content: String.trim(content),
          usage: %{
            prompt_tokens: usage["input_tokens"] || 0,
            completion_tokens: usage["output_tokens"] || 0,
            total_tokens: (usage["input_tokens"] || 0) + (usage["output_tokens"] || 0)
          }
        }}

      {:ok, %{status: status, body: body}} ->
        Logger.error("Anthropic error #{status}: #{inspect(body)}")
        {:error, "Anthropic error: #{status}"}

      {:error, reason} ->
        {:error, reason}
    end
  end

  # ──────────────────────────────────────────────────────────────────────────
  # Context compression
  # ──────────────────────────────────────────────────────────────────────────

  defp compress_context(messages, max_turns) do
    {system_msgs, conversation} = Enum.split_with(messages, &(&1.role == "system"))

    # Keep only recent turns
    recent = if length(conversation) > max_turns * 2 do
      Enum.take(conversation, -max_turns * 2)
    else
      conversation
    end

    system_msgs ++ recent
  end

  defp extract_system_message(messages) do
    {system, rest} = Enum.split_with(messages, &(&1[:role] == "system"))
    system_content = system |> Enum.map(& &1[:content]) |> Enum.join("\n\n")
    {system_content, rest}
  end

  defp format_messages_openai(messages) do
    Enum.map(messages, fn msg ->
      %{"role" => msg[:role] || msg["role"], "content" => msg[:content] || msg["content"]}
    end)
  end

  defp format_messages_anthropic(messages) do
    messages
    |> Enum.filter(&((&1[:role] || &1["role"]) in ["user", "assistant"]))
    |> Enum.map(fn msg ->
      %{"role" => msg[:role] || msg["role"], "content" => msg[:content] || msg["content"]}
    end)
  end
end
