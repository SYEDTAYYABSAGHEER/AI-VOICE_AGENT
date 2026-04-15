defmodule AiVoiceAgentWeb.CampaignsLive.Index do
  use AiVoiceAgentWeb, :live_view
  alias AiVoiceAgent.Campaigns
  alias Phoenix.PubSub

  @impl true
  def mount(_params, _session, socket) do
    org_id = socket.assigns.current_user.organization_id

    if connected?(socket) do
      PubSub.subscribe(AiVoiceAgent.PubSub, "org:#{org_id}:campaigns")
    end

    campaigns = Campaigns.list_campaigns(org_id)
    {:ok, socket |> assign(:page_title, "Campaigns") |> assign(:campaigns, campaigns)}
  end

  @impl true
  def handle_event("start_campaign", %{"id" => id}, socket) do
    campaign = Campaigns.get_campaign!(id)

    case Campaigns.start_campaign(campaign) do
      {:ok, updated} ->
        campaigns = update_in_list(socket.assigns.campaigns, updated)
        {:noreply, socket |> assign(:campaigns, campaigns) |> put_flash(:info, "Campaign started!")}

      {:error, reason} ->
        {:noreply, put_flash(socket, :error, "Failed to start: #{inspect(reason)}")}
    end
  end

  def handle_event("pause_campaign", %{"id" => id}, socket) do
    campaign = Campaigns.get_campaign!(id)
    {:ok, updated} = Campaigns.pause_campaign(campaign)
    campaigns = update_in_list(socket.assigns.campaigns, updated)
    {:noreply, socket |> assign(:campaigns, campaigns) |> put_flash(:info, "Campaign paused.")}
  end

  def handle_event("delete", %{"id" => id}, socket) do
    campaign = Campaigns.get_campaign!(id)
    {:ok, _} = Campaigns.delete_campaign(campaign)
    campaigns = Enum.reject(socket.assigns.campaigns, &(&1.id == id))
    {:noreply, socket |> assign(:campaigns, campaigns) |> put_flash(:info, "Campaign deleted.")}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div class="page">
      <div class="page-header">
        <div>
          <h1>Campaigns</h1>
          <p class="page-subtitle">Outbound calling campaigns</p>
        </div>
        <.link navigate="/dashboard/campaigns/new" class="btn btn-primary">+ New Campaign</.link>
      </div>

      <%= if Enum.empty?(@campaigns) do %>
        <div class="empty-page">
          <div class="empty-icon">📣</div>
          <h2>No campaigns yet</h2>
          <p>Create an outbound campaign to automatically dial contacts</p>
          <.link navigate="/dashboard/campaigns/new" class="btn btn-primary">Create Campaign</.link>
        </div>
      <% else %>
        <div class="campaign-cards">
          <%= for campaign <- @campaigns do %>
            <div class="campaign-card">
              <div class="campaign-card-header">
                <div>
                  <h3><%= campaign.name %></h3>
                  <p><%= campaign.description %></p>
                </div>
                <span class={"status-badge status--#{campaign.status}"}><%= campaign.status %></span>
              </div>

              <div class="campaign-stats">
                <div class="camp-stat">
                  <span class="camp-stat-value"><%= get_in(campaign.stats, ["total_contacts"]) || 0 %></span>
                  <span class="camp-stat-label">Total</span>
                </div>
                <div class="camp-stat">
                  <span class="camp-stat-value"><%= get_in(campaign.stats, ["dialed"]) || 0 %></span>
                  <span class="camp-stat-label">Dialed</span>
                </div>
                <div class="camp-stat">
                  <span class="camp-stat-value"><%= get_in(campaign.stats, ["answered"]) || 0 %></span>
                  <span class="camp-stat-label">Answered</span>
                </div>
                <div class="camp-stat">
                  <span class="camp-stat-value"><%= get_in(campaign.stats, ["completed"]) || 0 %></span>
                  <span class="camp-stat-label">Completed</span>
                </div>
              </div>

              <div class="campaign-progress">
                <div class="progress-bar">
                  <div class="progress-fill" style={"width: #{campaign_progress(campaign)}%"} />
                </div>
                <span><%= campaign_progress(campaign) %>% complete</span>
              </div>

              <div class="campaign-footer">
                <span class="campaign-window">
                  🕐 <%= campaign.call_window_start %> – <%= campaign.call_window_end %> <%= campaign.timezone %>
                </span>
                <div class="campaign-actions">
                  <%= case campaign.status do %>
                    <% "draft" -> %>
                      <button phx-click="start_campaign" phx-value-id={campaign.id} class="btn btn-sm btn-primary">▶ Start</button>
                    <% "running" -> %>
                      <button phx-click="pause_campaign" phx-value-id={campaign.id} class="btn btn-sm btn-warning">⏸ Pause</button>
                    <% "paused" -> %>
                      <button phx-click="start_campaign" phx-value-id={campaign.id} class="btn btn-sm btn-primary">▶ Resume</button>
                    <% _ -> %>
                  <% end %>
                  <.link navigate={"/dashboard/campaigns/#{campaign.id}"} class="btn btn-sm btn-ghost">View</.link>
                  <button phx-click="delete" phx-value-id={campaign.id} class="btn btn-sm btn-danger"
                    data-confirm="Delete campaign?">Delete</button>
                </div>
              </div>
            </div>
          <% end %>
        </div>
      <% end %>
    </div>
    """
  end

  defp campaign_progress(campaign) do
    total = get_in(campaign.stats, ["total_contacts"]) || 0
    done = get_in(campaign.stats, ["completed"]) || 0
    if total > 0, do: round(done / total * 100), else: 0
  end

  defp update_in_list(list, updated) do
    Enum.map(list, fn c -> if c.id == updated.id, do: updated, else: c end)
  end
end
