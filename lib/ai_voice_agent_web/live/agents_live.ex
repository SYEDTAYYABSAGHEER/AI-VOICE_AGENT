defmodule AiVoiceAgentWeb.AgentsLive.Index do
  use AiVoiceAgentWeb, :live_view
  alias AiVoiceAgent.Agents

  @impl true
  def mount(_params, _session, socket) do
    org_id = socket.assigns.current_user.organization_id
    agents = Agents.list_agents(org_id)
    {:ok, socket |> assign(:page_title, "Voice Agents") |> assign(:agents, agents)}
  end

  @impl true
  def handle_event("toggle_active", %{"id" => id}, socket) do
    agent = Agents.get_agent!(id)
    {:ok, updated} = Agents.update_agent(agent, %{is_active: !agent.is_active})
    agents = Enum.map(socket.assigns.agents, fn a -> if a.id == id, do: updated, else: a end)
    {:noreply, assign(socket, :agents, agents)}
  end

  def handle_event("delete", %{"id" => id}, socket) do
    agent = Agents.get_agent!(id)
    {:ok, _} = Agents.delete_agent(agent)
    agents = Enum.reject(socket.assigns.agents, &(&1.id == id))
    {:noreply, socket |> assign(:agents, agents) |> put_flash(:info, "Agent deleted.")}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div class="page">
      <div class="page-header">
        <div>
          <h1>Voice Agents</h1>
          <p class="page-subtitle">Configure AI agents that handle calls</p>
        </div>
        <.link navigate="/dashboard/agents/new" class="btn btn-primary">
          + New Agent
        </.link>
      </div>

      <div class="agents-table-container">
        <%= if Enum.empty?(@agents) do %>
          <div class="empty-page">
            <div class="empty-icon">🤖</div>
            <h2>No agents yet</h2>
            <p>Create your first AI voice agent to start handling calls</p>
            <.link navigate="/dashboard/agents/new" class="btn btn-primary">Create Agent</.link>
          </div>
        <% else %>
          <table class="data-table">
            <thead>
              <tr>
                <th>Agent</th>
                <th>Language</th>
                <th>Voice</th>
                <th>Use Case</th>
                <th>Calls</th>
                <th>Success</th>
                <th>Status</th>
                <th>Actions</th>
              </tr>
            </thead>
            <tbody>
              <%= for agent <- @agents do %>
                <tr>
                  <td>
                    <div class="agent-name-cell">
                      <span class="agent-name"><%= agent.name %></span>
                      <span class="agent-desc"><%= agent.description %></span>
                    </div>
                  </td>
                  <td>
                    <div class="language-tags">
                      <%= for lang <- agent.supported_languages do %>
                        <span class="lang-tag"><%= lang %></span>
                      <% end %>
                    </div>
                  </td>
                  <td>
                    <div class="voice-cell">
                      <%= if agent.is_cloned_voice do %>
                        <span class="cloned-badge">🎤 Cloned</span>
                      <% else %>
                        <span class="provider-badge"><%= agent.voice_provider %></span>
                      <% end %>
                    </div>
                  </td>
                  <td><span class="usecase-badge"><%= agent.use_case %></span></td>
                  <td><%= get_in(agent.stats, ["total_calls"]) || 0 %></td>
                  <td><%= get_in(agent.stats, ["success_rate"]) || 0 %>%</td>
                  <td>
                    <button
                      phx-click="toggle_active"
                      phx-value-id={agent.id}
                      class={"toggle-btn #{if agent.is_active, do: "active", else: "inactive"}"}
                    >
                      <%= if agent.is_active, do: "Active", else: "Inactive" %>
                    </button>
                  </td>
                  <td>
                    <div class="action-buttons">
                      <.link navigate={"/dashboard/agents/#{agent.id}"} class="btn btn-xs">View</.link>
                      <.link navigate={"/dashboard/agents/#{agent.id}/edit"} class="btn btn-xs btn-ghost">Edit</.link>
                      <.link navigate={"/dashboard/agents/#{agent.id}/voice-clone"} class="btn btn-xs btn-ghost">Clone Voice</.link>
                      <button phx-click="delete" phx-value-id={agent.id} class="btn btn-xs btn-danger"
                        data-confirm="Delete this agent?">Delete</button>
                    </div>
                  </td>
                </tr>
              <% end %>
            </tbody>
          </table>
        <% end %>
      </div>
    </div>
    """
  end
end

defmodule AiVoiceAgentWeb.AgentsLive.New do
  use AiVoiceAgentWeb, :live_view
  alias AiVoiceAgent.Agents
  alias AiVoiceAgent.Agents.VoiceAgent

  @impl true
  def mount(_params, _session, socket) do
    changeset = Agents.change_agent(%VoiceAgent{})
    {:ok,
     socket
     |> assign(:page_title, "New Agent")
     |> assign(:changeset, changeset)
     |> assign(:step, 1)}
  end

  @impl true
  def handle_event("validate", %{"voice_agent" => params}, socket) do
    changeset = Agents.change_agent(%VoiceAgent{}, params) |> Map.put(:action, :validate)
    {:noreply, assign(socket, :changeset, changeset)}
  end

  def handle_event("save", %{"voice_agent" => params}, socket) do
    org_id = socket.assigns.current_user.organization_id
    params = Map.put(params, "organization_id", org_id)

    case Agents.create_agent(params) do
      {:ok, agent} ->
        {:noreply,
         socket
         |> put_flash(:info, "Agent created successfully!")
         |> push_navigate(to: "/dashboard/agents/#{agent.id}")}

      {:error, changeset} ->
        {:noreply, assign(socket, :changeset, changeset)}
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div class="page page-narrow">
      <div class="page-header">
        <.link navigate="/dashboard/agents" class="back-btn">← Agents</.link>
        <h1>Create Voice Agent</h1>
      </div>

      <.form for={@changeset} phx-change="validate" phx-submit="save" class="agent-form">
        <!-- Step 1: Basic Info -->
        <div class="form-section">
          <h2>Basic Information</h2>
          <div class="form-grid">
            <div class="form-field">
              <label>Agent Name *</label>
              <.input field={@changeset[:name]} placeholder="e.g. Sales Assistant" />
            </div>
            <div class="form-field">
              <label>Use Case *</label>
              <.input field={@changeset[:use_case]} type="select"
                options={[{"Lead Generation", "lead_gen"}, {"Customer Support", "support"},
                           {"Appointment Booking", "booking"}, {"Query Handling", "query"}, {"General", "general"}]} />
            </div>
            <div class="form-field form-field--full">
              <label>Description</label>
              <.input field={@changeset[:description]} placeholder="What does this agent do?" />
            </div>
          </div>
        </div>

        <!-- Step 2: Language -->
        <div class="form-section">
          <h2>Language Configuration</h2>
          <div class="form-grid">
            <div class="form-field">
              <label>Primary Language *</label>
              <.input field={@changeset[:primary_language]} type="select"
                options={[
                  {"English (India)", "en-IN"}, {"Hindi", "hi-IN"},
                  {"Tamil", "ta-IN"}, {"Telugu", "te-IN"}, {"Kannada", "kn-IN"},
                  {"Malayalam", "ml-IN"}, {"Marathi", "mr-IN"},
                  {"Gujarati", "gu-IN"}, {"Punjabi", "pa-IN"}, {"Bengali", "bn-IN"}
                ]} />
            </div>
            <div class="form-field">
              <label>Auto-Detect Language</label>
              <.input field={@changeset[:auto_detect_language]} type="checkbox" />
              <p class="field-hint">Agent adapts language based on what caller speaks</p>
            </div>
          </div>
        </div>

        <!-- Step 3: Voice -->
        <div class="form-section">
          <h2>Voice Configuration</h2>
          <div class="form-grid">
            <div class="form-field">
              <label>Voice Provider</label>
              <.input field={@changeset[:voice_provider]} type="select"
                options={[{"ElevenLabs (Recommended)", "elevenlabs"}, {"Sarvam AI (Indic)", "sarvam"}, {"Azure Neural", "azure"}]} />
            </div>
            <div class="form-field">
              <label>Voice ID <span class="hint">(ElevenLabs)</span></label>
              <.input field={@changeset[:voice_id]} placeholder="Leave blank for default voice" />
              <p class="field-hint">Or use Voice Cloning to use a custom voice</p>
            </div>
          </div>
        </div>

        <!-- Step 4: AI / LLM -->
        <div class="form-section">
          <h2>AI Model</h2>
          <div class="form-grid">
            <div class="form-field">
              <label>LLM Provider</label>
              <.input field={@changeset[:llm_provider]} type="select"
                options={[{"OpenAI (Recommended)", "openai"}, {"Anthropic Claude", "anthropic"}]} />
            </div>
            <div class="form-field">
              <label>Model</label>
              <.input field={@changeset[:llm_model]} type="select"
                options={[{"GPT-4o (Best)", "gpt-4o"}, {"GPT-4o Mini (Fast)", "gpt-4o-mini"}, {"Claude Haiku (Fast)", "claude-haiku-4-5-20251001"}]} />
            </div>
            <div class="form-field form-field--full">
              <label>System Prompt</label>
              <.input field={@changeset[:system_prompt]} type="textarea" rows="6"
                placeholder="Instructions for the AI agent..." />
              <p class="field-hint">Leave blank for auto-generated prompt based on use case</p>
            </div>
          </div>
        </div>

        <!-- Step 5: Call Behavior -->
        <div class="form-section">
          <h2>Call Behavior</h2>
          <div class="form-grid">
            <div class="form-field">
              <label>Greeting Message</label>
              <.input field={@changeset[:greeting_message]} placeholder="Hello! How can I help you today?" />
            </div>
            <div class="form-field">
              <label>Farewell Message</label>
              <.input field={@changeset[:farewell_message]} placeholder="Thank you for calling. Goodbye!" />
            </div>
            <div class="form-field">
              <label>Silence Timeout (seconds)</label>
              <.input field={@changeset[:silence_timeout]} type="number" min="2" max="10" />
            </div>
            <div class="form-field">
              <label>Max Call Duration (seconds)</label>
              <.input field={@changeset[:max_call_duration]} type="number" min="60" max="3600" />
            </div>
          </div>
        </div>

        <!-- Step 6: CRM -->
        <div class="form-section">
          <h2>CRM Integration <span class="optional-badge">Optional</span></h2>
          <div class="form-grid">
            <div class="form-field">
              <label>CRM Provider</label>
              <.input field={@changeset[:crm_integration]} type="select"
                options={[{"None", ""}, {"Zoho CRM", "zoho"}, {"Bitrix24", "bitrix24"},
                           {"Salesforce", "salesforce"}, {"HubSpot", "hubspot"}]} />
            </div>
          </div>
        </div>

        <div class="form-actions">
          <.link navigate="/dashboard/agents" class="btn btn-ghost">Cancel</.link>
          <button type="submit" class="btn btn-primary">Create Agent</button>
        </div>
      </.form>
    </div>
    """
  end
end

defmodule AiVoiceAgentWeb.AgentsLive.VoiceClone do
  @moduledoc "Voice cloning UI - upload samples to clone a voice."
  use AiVoiceAgentWeb, :live_view
  alias AiVoiceAgent.Agents

  @impl true
  def mount(%{"id" => agent_id}, _session, socket) do
    agent = Agents.get_agent!(agent_id)
    clone_jobs = Agents.list_voice_clone_jobs(agent_id)

    {:ok,
     socket
     |> assign(:page_title, "Voice Cloning")
     |> assign(:agent, agent)
     |> assign(:clone_jobs, clone_jobs)
     |> assign(:uploading, false)
     |> allow_upload(:audio_samples, accept: ~w(.mp3 .wav .m4a .ogg), max_entries: 10, max_file_size: 50_000_000)}
  end

  @impl true
  def handle_event("validate_upload", _params, socket) do
    {:noreply, socket}
  end

  def handle_event("start_clone", %{"name" => name}, socket) do
    agent = socket.assigns.agent

    # Consume uploaded files and save to storage
    sample_urls = consume_uploaded_entries(socket, :audio_samples, fn %{path: path}, entry ->
      # In production: upload to S3/R2 and return URL
      dest = "/uploads/voice_samples/#{entry.client_name}"
      File.cp!(path, dest)
      {:ok, dest}
    end)

    case Agents.create_voice_clone_job(%{
      organization_id: agent.organization_id,
      voice_agent_id: agent.id,
      name: name,
      sample_urls: sample_urls,
      sample_count: length(sample_urls),
      provider: "elevenlabs"
    }) do
      {:ok, job} ->
        # Enqueue Oban worker
        %{"clone_job_id" => job.id}
        |> AiVoiceAgent.Workers.VoiceCloneWorker.new()
        |> Oban.insert()

        {:noreply,
         socket
         |> put_flash(:info, "Voice cloning started! This may take a few minutes.")
         |> push_navigate(to: "/dashboard/agents/#{agent.id}/voice-clone")}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, "Failed to start voice cloning.")}
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div class="page page-narrow">
      <div class="page-header">
        <.link navigate={"/dashboard/agents/#{@agent.id}"} class="back-btn">← <%= @agent.name %></.link>
        <h1>Voice Cloning</h1>
      </div>

      <div class="voice-clone-info card">
        <h2>🎤 Clone a Custom Voice</h2>
        <p>Upload 3–10 clear audio samples (each 30 seconds to 3 minutes) of the voice to clone.
           The AI will learn the voice characteristics and use it for all calls from this agent.</p>
        <ul class="tips">
          <li>Use a quiet environment with no background noise</li>
          <li>Speak naturally and clearly</li>
          <li>Total audio should be at least 3 minutes</li>
          <li>Supported: MP3, WAV, M4A, OGG</li>
        </ul>
      </div>

      <div class="card mt-4">
        <h2>Upload Audio Samples</h2>
        <.form phx-submit="start_clone" phx-change="validate_upload">
          <div class="form-field">
            <label>Voice Name</label>
            <input type="text" name="name" placeholder="e.g. Raj's Voice" class="input" required />
          </div>

          <div class="upload-zone" phx-drop-target={@uploads.audio_samples.ref}>
            <.live_file_input upload={@uploads.audio_samples} />
            <div class="upload-instructions">
              <span class="upload-icon">🎵</span>
              <p>Drag & drop audio files here or click to browse</p>
              <p class="upload-hint">MP3, WAV, M4A, OGG · Max 50MB per file · Up to 10 files</p>
            </div>
          </div>

          <!-- Upload progress -->
          <%= for entry <- @uploads.audio_samples.entries do %>
            <div class="upload-entry">
              <span><%= entry.client_name %></span>
              <div class="progress-bar">
                <div class="progress-fill" style={"width: #{entry.progress}%"} />
              </div>
              <button type="button" phx-click="cancel_upload" phx-value-ref={entry.ref}>✕</button>
            </div>
          <% end %>

          <button type="submit" class="btn btn-primary mt-4"
            disabled={Enum.empty?(@uploads.audio_samples.entries)}>
            Start Voice Cloning
          </button>
        </.form>
      </div>

      <!-- Existing clone jobs -->
      <%= if not Enum.empty?(@clone_jobs) do %>
        <div class="card mt-4">
          <h2>Clone History</h2>
          <table class="data-table">
            <thead><tr><th>Name</th><th>Samples</th><th>Status</th><th>Created</th><th>Action</th></tr></thead>
            <tbody>
              <%= for job <- @clone_jobs do %>
                <tr>
                  <td><%= job.name %></td>
                  <td><%= job.sample_count %></td>
                  <td><span class={"status-badge status--#{job.status}"}><%= job.status %></span></td>
                  <td><%= Calendar.strftime(job.inserted_at, "%d %b %Y") %></td>
                  <td>
                    <%= if job.status == "ready" do %>
                      <button class="btn btn-xs btn-primary">Use This Voice</button>
                    <% end %>
                  </td>
                </tr>
              <% end %>
            </tbody>
          </table>
        </div>
      <% end %>
    </div>
    """
  end
end
