defmodule AiVoiceAgentWeb.DashboardLive do
  @moduledoc """
  Main dashboard - real-time overview of calls, agents, campaigns.
  Updates live via PubSub.
  """
  use AiVoiceAgentWeb, :live_view

  alias AiVoiceAgent.{Calls, Agents, Campaigns, Analytics}
  alias Phoenix.PubSub

  @refresh_interval 30_000

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket) do
      PubSub.subscribe(AiVoiceAgent.PubSub, "org:#{socket.assigns.current_user.organization_id}:events")
      Process.send_after(self(), :refresh, @refresh_interval)
    end

    org_id = socket.assigns.current_user.organization_id

    {:ok,
     socket
     |> assign(:page_title, "Dashboard")
     |> assign_stats(org_id)
     |> assign_active_calls(org_id)
     |> assign_recent_calls(org_id)
     |> assign_agents(org_id)}
  end

  @impl true
  def handle_info(:refresh, socket) do
    org_id = socket.assigns.current_user.organization_id
    Process.send_after(self(), :refresh, @refresh_interval)
    {:noreply, socket |> assign_stats(org_id) |> assign_active_calls(org_id)}
  end

  def handle_info({:call_started, call}, socket) do
    active = [call | socket.assigns.active_calls] |> Enum.take(20)
    {:noreply, assign(socket, :active_calls, active)}
  end

  def handle_info({:call_ended, call}, socket) do
    active = Enum.reject(socket.assigns.active_calls, &(&1.id == call.id))
    {:noreply, socket |> assign(:active_calls, active) |> update_stat(:total_calls_today)}
  end

  def handle_info(_, socket), do: {:noreply, socket}

  @impl true
  def render(assigns) do
    ~H"""
    <div class="dashboard-root">
      <!-- Page header -->
      <div class="page-header">
        <h1>Dashboard</h1>
        <span class="live-badge">● LIVE</span>
      </div>

      <!-- KPI Stats row -->
      <div class="stats-grid">
        <.stat_card
          title="Calls Today"
          value={@stats.calls_today}
          delta={@stats.calls_today_delta}
          icon="phone"
          color="blue"
        />
        <.stat_card
          title="Active Calls"
          value={@stats.active_calls}
          icon="phone-incoming"
          color="green"
          live={true}
        />
        <.stat_card
          title="Avg Duration"
          value={"#{@stats.avg_duration}s"}
          delta={@stats.avg_duration_delta}
          icon="clock"
          color="amber"
        />
        <.stat_card
          title="Success Rate"
          value={"#{@stats.success_rate}%"}
          delta={@stats.success_rate_delta}
          icon="check-circle"
          color="emerald"
        />
        <.stat_card
          title="Active Campaigns"
          value={@stats.active_campaigns}
          icon="megaphone"
          color="purple"
        />
        <.stat_card
          title="Tokens Used Today"
          value={format_number(@stats.tokens_today)}
          icon="cpu-chip"
          color="slate"
        />
      </div>

      <!-- Two-column layout -->
      <div class="dashboard-grid">
        <!-- Active Calls (real-time) -->
        <div class="card">
          <div class="card-header">
            <h2>Active Calls</h2>
            <span class="badge badge-green"><%= length(@active_calls) %> live</span>
          </div>
          <div class="call-list">
            <%= if Enum.empty?(@active_calls) do %>
              <div class="empty-state">No active calls right now</div>
            <% else %>
              <%= for call <- @active_calls do %>
                <.active_call_row call={call} />
              <% end %>
            <% end %>
          </div>
        </div>

        <!-- Recent Calls -->
        <div class="card">
          <div class="card-header">
            <h2>Recent Calls</h2>
            <.link navigate="/dashboard/calls" class="view-all">View all</.link>
          </div>
          <div class="call-list">
            <%= for call <- @recent_calls do %>
              <.recent_call_row call={call} />
            <% end %>
          </div>
        </div>
      </div>

      <!-- Agents status row -->
      <div class="card mt-6">
        <div class="card-header">
          <h2>Voice Agents</h2>
          <.link navigate="/dashboard/agents/new" class="btn btn-primary btn-sm">+ New Agent</.link>
        </div>
        <div class="agents-grid">
          <%= for agent <- @agents do %>
            <.agent_card agent={agent} />
          <% end %>
        </div>
      </div>
    </div>
    """
  end

  # ── Components ─────────────────────────────────────────────────────────────

  defp stat_card(assigns) do
    ~H"""
    <div class={"stat-card stat-card--#{@color}"}>
      <div class="stat-icon"><.icon name={"hero-#{@icon}"} /></div>
      <div class="stat-body">
        <p class="stat-title"><%= @title %></p>
        <p class="stat-value"><%= @value %></p>
        <%= if assigns[:delta] do %>
          <p class={"stat-delta #{if @delta >= 0, do: "positive", else: "negative"}"}>
            <%= if @delta >= 0, do: "▲", else: "▼" %> <%= abs(@delta) %>%
          </p>
        <% end %>
      </div>
      <%= if assigns[:live] do %>
        <span class="live-dot" />
      <% end %>
    </div>
    """
  end

  defp active_call_row(assigns) do
    ~H"""
    <div class="call-row">
      <div class="call-direction">
        <%= if @call.direction == "inbound", do: "↙", else: "↗" %>
      </div>
      <div class="call-info">
        <span class="call-number"><%= @call.from_number || @call.to_number %></span>
        <span class="call-agent"><%= @call.voice_agent && @call.voice_agent.name %></span>
      </div>
      <div class="call-duration live-timer" data-started={DateTime.to_unix(@call.answered_at || @call.initiated_at)}>
        ...
      </div>
      <.link navigate={"/dashboard/calls/#{@call.id}"} class="btn btn-xs">View</.link>
    </div>
    """
  end

  defp recent_call_row(assigns) do
    ~H"""
    <div class="call-row">
      <div class={"call-outcome outcome--#{@call.outcome || "unknown"}"}>
        <%= outcome_icon(@call.outcome) %>
      </div>
      <div class="call-info">
        <span class="call-number"><%= @call.from_number || @call.to_number %></span>
        <span class="call-time"><%= format_time(@call.initiated_at) %></span>
      </div>
      <div class="call-duration"><%= @call.duration_seconds %>s</div>
      <div class={"sentiment sentiment--#{@call.sentiment || "neutral"}"}><%= @call.sentiment || "—" %></div>
    </div>
    """
  end

  defp agent_card(assigns) do
    ~H"""
    <div class="agent-card">
      <div class={"agent-status-dot #{if @agent.is_active, do: "active", else: "inactive"}"} />
      <div class="agent-info">
        <h3><%= @agent.name %></h3>
        <p class="agent-usecase"><%= @agent.use_case %> · <%= @agent.primary_language %></p>
      </div>
      <div class="agent-stats">
        <span><%= get_in(@agent.stats, ["total_calls"]) || 0 %> calls</span>
        <span><%= get_in(@agent.stats, ["success_rate"]) || 0 %>% success</span>
      </div>
      <.link navigate={"/dashboard/agents/#{@agent.id}"} class="btn btn-xs btn-ghost">Manage</.link>
    </div>
    """
  end

  # ── Assigns helpers ─────────────────────────────────────────────────────────

  defp assign_stats(socket, org_id) do
    stats = Analytics.dashboard_stats(org_id)
    assign(socket, :stats, stats)
  end

  defp assign_active_calls(socket, org_id) do
    calls = Calls.list_active_calls(org_id)
    assign(socket, :active_calls, calls)
  end

  defp assign_recent_calls(socket, org_id) do
    calls = Calls.list_recent_calls(org_id, limit: 10)
    assign(socket, :recent_calls, calls)
  end

  defp assign_agents(socket, org_id) do
    agents = Agents.list_agents(org_id)
    assign(socket, :agents, agents)
  end

  defp update_stat(socket, _key) do
    assign_stats(socket, socket.assigns.current_user.organization_id)
  end

  defp outcome_icon("success"), do: "✓"
  defp outcome_icon("failed"), do: "✗"
  defp outcome_icon("busy"), do: "⊘"
  defp outcome_icon("no_answer"), do: "⊘"
  defp outcome_icon(_), do: "–"

  defp format_time(nil), do: "—"
  defp format_time(dt), do: Calendar.strftime(dt, "%H:%M")

  defp format_number(n) when n >= 1_000_000, do: "#{Float.round(n / 1_000_000, 1)}M"
  defp format_number(n) when n >= 1_000, do: "#{Float.round(n / 1_000, 1)}K"
  defp format_number(n), do: to_string(n)
end
