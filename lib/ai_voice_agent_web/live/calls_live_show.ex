defmodule AiVoiceAgentWeb.CallsLive.Show do
  @moduledoc """
  Live call detail page.
  Shows real-time transcript as the call progresses.
  For completed calls, shows full transcript + summary + sentiment.
  """
  use AiVoiceAgentWeb, :live_view

  alias AiVoiceAgent.Calls
  alias Phoenix.PubSub

  @impl true
  def mount(%{"id" => call_id}, _session, socket) do
    call = Calls.get_call_with_transcript!(call_id)

    if connected?(socket) and call.status == "in_progress" do
      PubSub.subscribe(AiVoiceAgent.PubSub, "call:#{call_id}")
    end

    {:ok,
     socket
     |> assign(:page_title, "Call #{String.slice(call_id, 0, 8)}")
     |> assign(:call, call)
     |> assign(:transcript_messages, transcript_messages(call))
     |> assign(:is_live, call.status == "in_progress")}
  end

  @impl true
  def handle_info({:transcript_update, %{user: user_text, assistant: ai_text, language: lang, turn: turn}}, socket) do
    new_messages = socket.assigns.transcript_messages ++ [
      %{role: "user", content: user_text, language: lang, turn: turn},
      %{role: "assistant", content: ai_text, language: lang, turn: turn}
    ]

    {:noreply, assign(socket, :transcript_messages, new_messages)}
  end

  def handle_info({:call_ended, _}, socket) do
    call = Calls.get_call_with_transcript!(socket.assigns.call.id)
    {:noreply, socket |> assign(:call, call) |> assign(:is_live, false)}
  end

  def handle_info(_, socket), do: {:noreply, socket}

  @impl true
  def render(assigns) do
    ~H"""
    <div class="call-detail">
      <!-- Header -->
      <div class="call-detail-header">
        <.link navigate="/dashboard/calls" class="back-btn">← Calls</.link>
        <div class="call-status-badge">
          <span class={"status-badge status--#{@call.status}"}><%= @call.status %></span>
          <%= if @is_live do %>
            <span class="recording-indicator">● REC</span>
          <% end %>
        </div>
      </div>

      <div class="call-detail-grid">
        <!-- Left: Metadata -->
        <div class="call-meta-panel">
          <h2>Call Details</h2>
          <dl class="meta-list">
            <dt>Direction</dt><dd><%= String.capitalize(@call.direction) %></dd>
            <dt>From</dt><dd><%= @call.from_number || "—" %></dd>
            <dt>To</dt><dd><%= @call.to_number || "—" %></dd>
            <dt>Started</dt><dd><%= format_datetime(@call.initiated_at) %></dd>
            <dt>Duration</dt><dd><%= @call.duration_seconds %>s</dd>
            <dt>Language</dt><dd><%= @call.detected_language || "—" %></dd>
            <dt>Sentiment</dt>
            <dd>
              <span class={"sentiment-badge sentiment--#{@call.sentiment || "neutral"}"}><%= @call.sentiment || "—" %></span>
            </dd>
            <dt>Outcome</dt>
            <dd>
              <span class={"outcome-badge outcome--#{@call.outcome || "unknown"}"}><%= @call.outcome || "—" %></span>
            </dd>
          </dl>

          <%= if @call.summary do %>
            <div class="call-summary">
              <h3>AI Summary</h3>
              <p><%= @call.summary %></p>
            </div>
          <% end %>

          <%= if @call.recording_url do %>
            <div class="call-recording">
              <h3>Recording</h3>
              <audio controls src={@call.recording_url} />
            </div>
          <% end %>

          <div class="call-costs">
            <h3>Usage</h3>
            <dl class="meta-list">
              <dt>LLM Tokens</dt><dd><%= @call.llm_tokens_used %></dd>
              <dt>STT Time</dt><dd><%= @call.stt_duration_ms %>ms</dd>
              <dt>TTS Chars</dt><dd><%= @call.tts_chars_synthesized %></dd>
            </dl>
          </div>
        </div>

        <!-- Right: Transcript -->
        <div class="transcript-panel">
          <div class="transcript-header">
            <h2>Transcript</h2>
            <%= if @is_live do %>
              <span class="live-badge">● LIVE</span>
            <% end %>
          </div>

          <div class="transcript-messages" id="transcript-scroll" phx-update="append">
            <%= if Enum.empty?(@transcript_messages) do %>
              <div class="empty-transcript">
                <%= if @is_live do %>
                  <span class="typing-indicator">Waiting for speech...</span>
                <% else %>
                  No transcript available
                <% end %>
              </div>
            <% else %>
              <%= for {msg, i} <- Enum.with_index(@transcript_messages) do %>
                <div id={"msg-#{i}"} class={"message message--#{msg.role}"}>
                  <div class="message-meta">
                    <span class="message-role"><%= if msg.role == "user", do: "Caller", else: "Agent" %></span>
                    <%= if msg[:language] do %>
                      <span class="message-lang"><%= msg.language %></span>
                    <% end %>
                  </div>
                  <div class="message-content"><%= msg.content %></div>
                </div>
              <% end %>
            <% end %>
          </div>

          <!-- Auto-scroll to bottom for live calls -->
          <%= if @is_live do %>
            <script>
              const el = document.getElementById('transcript-scroll');
              if (el) el.scrollTop = el.scrollHeight;
            </script>
          <% end %>
        </div>
      </div>
    </div>
    """
  end

  defp transcript_messages(%{transcript: nil}), do: []
  defp transcript_messages(%{transcript: t}) when not is_nil(t), do: t.messages || []
  defp transcript_messages(_), do: []

  defp format_datetime(nil), do: "—"
  defp format_datetime(dt), do: Calendar.strftime(dt, "%d %b %Y %H:%M:%S")
end
