defmodule AiVoiceAgent.Analytics do
  @moduledoc "Analytics queries and aggregations."
  import Ecto.Query
  alias AiVoiceAgent.Repo
  alias AiVoiceAgent.Calls.Call

  @doc "Dashboard KPI stats for an organization."
  def dashboard_stats(org_id) do
    today = Date.utc_today()
    yesterday = Date.add(today, -1)

    today_calls = calls_count(org_id, today)
    yesterday_calls = calls_count(org_id, yesterday)
    calls_delta = calc_delta(today_calls, yesterday_calls)

    active = active_calls_count(org_id)
    avg_dur = avg_duration(org_id, today)
    yesterday_avg = avg_duration(org_id, yesterday)

    success = success_rate(org_id, today)
    yesterday_success = success_rate(org_id, yesterday)

    %{
      calls_today: today_calls,
      calls_today_delta: calls_delta,
      active_calls: active,
      avg_duration: avg_dur,
      avg_duration_delta: calc_delta(avg_dur, yesterday_avg),
      success_rate: success,
      success_rate_delta: calc_delta(success, yesterday_success),
      active_campaigns: active_campaigns_count(org_id),
      tokens_today: tokens_used_today(org_id, today)
    }
  end

  @doc "Hourly call volume for the last 24 hours."
  def hourly_call_volume(org_id) do
    now = DateTime.utc_now()
    since = DateTime.add(now, -24 * 3600)

    from(c in Call,
      where: c.organization_id == ^org_id and c.initiated_at >= ^since,
      group_by: fragment("date_trunc('hour', ?)", c.initiated_at),
      select: {fragment("date_trunc('hour', ?)", c.initiated_at), count(c.id)}
    )
    |> Repo.all()
    |> Enum.map(fn {hour, count} -> %{hour: hour, count: count} end)
  end

  @doc "Call outcomes breakdown."
  def outcomes_breakdown(org_id, days \\ 7) do
    since = DateTime.add(DateTime.utc_now(), -days * 86_400)

    from(c in Call,
      where: c.organization_id == ^org_id and c.initiated_at >= ^since and not is_nil(c.outcome),
      group_by: c.outcome,
      select: {c.outcome, count(c.id)}
    )
    |> Repo.all()
    |> Enum.into(%{})
  end

  @doc "Language distribution."
  def language_distribution(org_id, days \\ 7) do
    since = DateTime.add(DateTime.utc_now(), -days * 86_400)

    from(c in Call,
      where: c.organization_id == ^org_id and c.initiated_at >= ^since and not is_nil(c.detected_language),
      group_by: c.detected_language,
      select: {c.detected_language, count(c.id)}
    )
    |> Repo.all()
    |> Enum.into(%{})
  end

  def record_call_completed(call, agent) do
    # Update agent stats
    stats = %{
      "total_calls" => (get_in(agent.stats, ["total_calls"]) || 0) + 1
    }

    AiVoiceAgent.Repo.update_all(
      from(a in AiVoiceAgent.Agents.VoiceAgent, where: a.id == ^agent.id),
      set: [stats: stats]
    )
  end

  # ── Private ────────────────────────────────────────────────────────────────

  defp calls_count(org_id, date) do
    from(c in Call,
      where: c.organization_id == ^org_id and fragment("?::date", c.initiated_at) == ^date
    ) |> Repo.aggregate(:count)
  end

  defp active_calls_count(org_id) do
    from(c in Call,
      where: c.organization_id == ^org_id and c.status == "in_progress"
    ) |> Repo.aggregate(:count)
  end

  defp avg_duration(org_id, date) do
    result = from(c in Call,
      where: c.organization_id == ^org_id and
             fragment("?::date", c.initiated_at) == ^date and
             c.status == "completed" and
             c.duration_seconds > 0,
      select: avg(c.duration_seconds)
    ) |> Repo.one()

    if result, do: round(result), else: 0
  end

  defp success_rate(org_id, date) do
    total = calls_count(org_id, date)
    if total == 0 do
      0
    else
      successful = from(c in Call,
        where: c.organization_id == ^org_id and
               fragment("?::date", c.initiated_at) == ^date and
               c.outcome == "success"
      ) |> Repo.aggregate(:count)

      round(successful / total * 100)
    end
  end

  defp active_campaigns_count(org_id) do
    from(c in AiVoiceAgent.Campaigns.Campaign,
      where: c.organization_id == ^org_id and c.status == "running"
    ) |> Repo.aggregate(:count)
  end

  defp tokens_used_today(org_id, date) do
    from(c in Call,
      where: c.organization_id == ^org_id and fragment("?::date", c.initiated_at) == ^date,
      select: sum(c.llm_tokens_used)
    ) |> Repo.one() || 0
  end

  defp calc_delta(_, 0), do: 0
  defp calc_delta(current, previous) do
    round((current - previous) / previous * 100)
  end
end
