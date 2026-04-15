defmodule AiVoiceAgent.Integrations.CrmService do
  @moduledoc """
  Unified CRM integration layer.
  Supports: Zoho CRM, Bitrix24, Salesforce, HubSpot.
  Syncs call records, contacts, and notes post-call.
  """
  require Logger

  alias AiVoiceAgent.Calls.Call
  alias AiVoiceAgent.Contacts.Contact

  @doc """
  Sync a completed call to the configured CRM.
  Creates/updates lead, logs call activity, adds transcript note.
  """
  def sync_call(%Call{} = call, agent, contact) do
    integration = agent.crm_integration
    config = agent.crm_config

    Logger.info("Syncing call #{call.id} to CRM: #{integration}")

    case integration do
      "zoho" -> sync_to_zoho(call, contact, config)
      "bitrix24" -> sync_to_bitrix24(call, contact, config)
      "salesforce" -> sync_to_salesforce(call, contact, config)
      "hubspot" -> sync_to_hubspot(call, contact, config)
      _ ->
        Logger.debug("No CRM integration configured for agent")
        {:ok, :skipped}
    end
  end

  # ──────────────────────────────────────────────────────────────────────────
  # Zoho CRM
  # ──────────────────────────────────────────────────────────────────────────

  defp sync_to_zoho(call, contact, config) do
    access_token = get_zoho_token(config)
    base_url = Application.get_env(:ai_voice_agent, :zoho)[:base_url]

    with {:ok, lead_id} <- upsert_zoho_lead(base_url, access_token, contact),
         {:ok, activity_id} <- create_zoho_call_activity(base_url, access_token, call, lead_id) do

      Logger.info("Zoho sync successful: lead=#{lead_id}, activity=#{activity_id}")
      {:ok, %{provider: :zoho, lead_id: lead_id, activity_id: activity_id}}
    else
      {:error, reason} ->
        Logger.error("Zoho sync failed: #{inspect(reason)}")
        {:error, reason}
    end
  end

  defp upsert_zoho_lead(base_url, token, contact) do
    search_url = "#{base_url}/Leads/search?criteria=(Phone:equals:#{URI.encode(contact.phone)})"

    case Req.get(search_url, headers: zoho_headers(token)) do
      {:ok, %{status: 200, body: %{"data" => [existing | _]}}} ->
        # Update existing
        lead_id = existing["id"]
        Req.put("#{base_url}/Leads/#{lead_id}",
          json: %{"data" => [zoho_lead_data(contact)]},
          headers: zoho_headers(token)
        )
        {:ok, lead_id}

      {:ok, %{status: 204}} ->
        # Create new
        case Req.post("#{base_url}/Leads",
          json: %{"data" => [zoho_lead_data(contact)]},
          headers: zoho_headers(token)
        ) do
          {:ok, %{status: 201, body: %{"data" => [%{"details" => %{"id" => lead_id}}]}}} ->
            {:ok, lead_id}
          other ->
            {:error, "Zoho lead creation failed: #{inspect(other)}"}
        end

      other ->
        {:error, "Zoho lead search failed: #{inspect(other)}"}
    end
  end

  defp create_zoho_call_activity(base_url, token, call, lead_id) do
    outcome = call.outcome || "success"
    duration_mins = div(call.duration_seconds || 0, 60)

    activity = %{
      "Subject" => "AI Voice Agent Call - #{DateTime.to_string(call.initiated_at || DateTime.utc_now())}",
      "Call_Type" => if(call.direction == "inbound", do: "Inbound", else: "Outbound"),
      "Call_Status" => zoho_call_status(outcome),
      "Call_Duration" => "#{duration_mins}",
      "Call_Start_Time" => DateTime.to_iso8601(call.initiated_at || DateTime.utc_now()),
      "Description" => call.summary || "AI Voice Agent call",
      "Who_Id" => %{"id" => lead_id, "type" => "Leads"}
    }

    case Req.post("#{base_url}/Calls",
      json: %{"data" => [activity]},
      headers: zoho_headers(token)
    ) do
      {:ok, %{status: 201, body: %{"data" => [%{"details" => %{"id" => id}}]}}} -> {:ok, id}
      {:ok, %{status: 200, body: %{"data" => [%{"details" => %{"id" => id}}]}}} -> {:ok, id}
      other -> {:error, "Zoho activity failed: #{inspect(other)}"}
    end
  end

  defp zoho_lead_data(contact) do
    %{
      "Last_Name" => contact.name || "Unknown",
      "Phone" => contact.phone,
      "Email" => contact.email,
      "Lead_Source" => "AI Voice Agent",
      "Description" => "Contact via AI Voice Agent platform"
    }
  end

  defp zoho_headers(token), do: [{"Authorization", "Zoho-oauthtoken #{token}"}]

  defp get_zoho_token(config) do
    # Zoho OAuth2 token refresh
    case Cachex.get(:voice_agent_cache, "zoho_token_#{config["org_id"]}") do
      {:ok, token} when not is_nil(token) -> token
      _ -> refresh_zoho_token(config)
    end
  end

  defp refresh_zoho_token(config) do
    body = %{
      grant_type: "refresh_token",
      client_id: config["client_id"] || Application.get_env(:ai_voice_agent, :zoho)[:client_id],
      client_secret: config["client_secret"] || Application.get_env(:ai_voice_agent, :zoho)[:client_secret],
      refresh_token: config["refresh_token"]
    }

    case Req.post("https://accounts.zoho.in/oauth/v2/token", form: body) do
      {:ok, %{status: 200, body: %{"access_token" => token, "expires_in" => expires_in}}} ->
        Cachex.put(:voice_agent_cache, "zoho_token", token, ttl: :timer.seconds(expires_in - 60))
        token

      _ -> config["access_token"]
    end
  end

  defp zoho_call_status("success"), do: "Completed"
  defp zoho_call_status("failed"), do: "Not Connected"
  defp zoho_call_status("busy"), do: "Busy"
  defp zoho_call_status("no_answer"), do: "No Answer"
  defp zoho_call_status(_), do: "Completed"

  # ──────────────────────────────────────────────────────────────────────────
  # Bitrix24
  # ──────────────────────────────────────────────────────────────────────────

  defp sync_to_bitrix24(call, contact, config) do
    webhook_url = config["webhook_url"] || Application.get_env(:ai_voice_agent, :bitrix24)[:webhook_url]

    with {:ok, lead_id} <- upsert_bitrix_lead(webhook_url, contact),
         {:ok, activity_id} <- create_bitrix_activity(webhook_url, call, lead_id) do
      {:ok, %{provider: :bitrix24, lead_id: lead_id, activity_id: activity_id}}
    end
  end

  defp upsert_bitrix_lead(webhook_url, contact) do
    # Search for existing lead by phone
    search_params = %{"FILTER[PHONE]" => contact.phone, "SELECT[]" => "ID"}

    case Req.get("#{webhook_url}/crm.lead.list.json", params: search_params) do
      {:ok, %{status: 200, body: %{"result" => [%{"ID" => id} | _]}}} ->
        {:ok, id}

      _ ->
        # Create new lead
        lead_data = %{
          "fields[TITLE]" => "AI Call - #{contact.name || contact.phone}",
          "fields[NAME]" => contact.name || "",
          "fields[PHONE][0][VALUE]" => contact.phone,
          "fields[PHONE][0][VALUE_TYPE]" => "WORK",
          "fields[EMAIL][0][VALUE]" => contact.email || "",
          "fields[SOURCE_ID]" => "CALL",
          "fields[COMMENTS]" => "Lead via AI Voice Agent"
        }

        case Req.post("#{webhook_url}/crm.lead.add.json", form: lead_data) do
          {:ok, %{status: 200, body: %{"result" => id}}} -> {:ok, to_string(id)}
          other -> {:error, "Bitrix lead creation failed: #{inspect(other)}"}
        end
    end
  end

  defp create_bitrix_activity(webhook_url, call, lead_id) do
    params = %{
      "fields[OWNER_TYPE_ID]" => 1,   # Lead
      "fields[OWNER_ID]" => lead_id,
      "fields[TYPE_ID]" => 2,          # Call
      "fields[SUBJECT]" => "AI Voice Agent Call",
      "fields[DESCRIPTION]" => call.summary || "AI Voice Agent call",
      "fields[COMPLETED]" => "Y",
      "fields[DURATION]" => call.duration_seconds || 0,
      "fields[DIRECTION]" => if(call.direction == "inbound", do: 1, else: 2),
      "fields[START_TIME]" => DateTime.to_iso8601(call.initiated_at || DateTime.utc_now()),
      "fields[END_TIME]" => DateTime.to_iso8601(call.ended_at || DateTime.utc_now())
    }

    case Req.post("#{webhook_url}/crm.activity.add.json", form: params) do
      {:ok, %{status: 200, body: %{"result" => id}}} -> {:ok, to_string(id)}
      other -> {:error, "Bitrix activity failed: #{inspect(other)}"}
    end
  end

  # ──────────────────────────────────────────────────────────────────────────
  # Salesforce
  # ──────────────────────────────────────────────────────────────────────────

  defp sync_to_salesforce(call, contact, config) do
    with {:ok, access_token, instance_url} <- get_salesforce_token(config),
         {:ok, lead_id} <- upsert_salesforce_lead(instance_url, access_token, contact),
         {:ok, task_id} <- create_salesforce_task(instance_url, access_token, call, lead_id) do
      {:ok, %{provider: :salesforce, lead_id: lead_id, task_id: task_id}}
    end
  end

  defp upsert_salesforce_lead(instance_url, token, contact) do
    # SOQL search by phone
    soql = "SELECT Id FROM Lead WHERE Phone = '#{contact.phone}' LIMIT 1"
    query_url = "#{instance_url}/services/data/v57.0/query?q=#{URI.encode(soql)}"

    case Req.get(query_url, headers: sf_headers(token)) do
      {:ok, %{status: 200, body: %{"records" => [%{"Id" => id} | _]}}} ->
        {:ok, id}

      {:ok, %{status: 200, body: %{"records" => []}}} ->
        # Create lead
        lead = %{
          "LastName" => contact.name || "Unknown",
          "Phone" => contact.phone,
          "Email" => contact.email,
          "Company" => "Unknown",
          "LeadSource" => "Phone"
        }

        case Req.post("#{instance_url}/services/data/v57.0/sobjects/Lead",
          json: lead,
          headers: sf_headers(token)
        ) do
          {:ok, %{status: 201, body: %{"id" => id}}} -> {:ok, id}
          other -> {:error, "SF lead creation failed: #{inspect(other)}"}
        end

      other -> {:error, "SF query failed: #{inspect(other)}"}
    end
  end

  defp create_salesforce_task(instance_url, token, call, lead_id) do
    task = %{
      "Subject" => "AI Voice Agent Call - #{DateTime.to_date(call.initiated_at || DateTime.utc_now())}",
      "WhoId" => lead_id,
      "Status" => "Completed",
      "Type" => "Call",
      "CallType" => if(call.direction == "inbound", do: "Inbound", else: "Outbound"),
      "CallDurationInSeconds" => call.duration_seconds || 0,
      "Description" => call.summary || "AI Voice Agent call"
    }

    case Req.post("#{instance_url}/services/data/v57.0/sobjects/Task",
      json: task,
      headers: sf_headers(token)
    ) do
      {:ok, %{status: 201, body: %{"id" => id}}} -> {:ok, id}
      other -> {:error, "SF task creation failed: #{inspect(other)}"}
    end
  end

  defp get_salesforce_token(config) do
    sf_config = Application.get_env(:ai_voice_agent, :salesforce)

    body = %{
      grant_type: "password",
      client_id: config["client_id"] || sf_config[:client_id],
      client_secret: config["client_secret"] || sf_config[:client_secret],
      username: config["username"] || sf_config[:username],
      password: "#{config["password"] || sf_config[:password]}#{config["security_token"] || sf_config[:security_token]}"
    }

    case Req.post("#{sf_config[:base_url]}/services/oauth2/token", form: body) do
      {:ok, %{status: 200, body: %{"access_token" => token, "instance_url" => url}}} ->
        {:ok, token, url}
      other ->
        {:error, "SF auth failed: #{inspect(other)}"}
    end
  end

  defp sf_headers(token), do: [{"Authorization", "Bearer #{token}"}, {"Content-Type", "application/json"}]

  # ──────────────────────────────────────────────────────────────────────────
  # HubSpot (basic)
  # ──────────────────────────────────────────────────────────────────────────

  defp sync_to_hubspot(call, contact, config) do
    api_key = config["api_key"]
    base = "https://api.hubapi.com"

    with {:ok, contact_id} <- upsert_hubspot_contact(base, api_key, contact),
         {:ok, _} <- create_hubspot_engagement(base, api_key, call, contact_id) do
      {:ok, %{provider: :hubspot, contact_id: contact_id}}
    end
  end

  defp upsert_hubspot_contact(base, api_key, contact) do
    case Req.post("#{base}/crm/v3/objects/contacts/search",
      json: %{"filterGroups" => [%{"filters" => [%{"propertyName" => "phone", "operator" => "EQ", "value" => contact.phone}]}]},
      headers: [{"Authorization", "Bearer #{api_key}"}]
    ) do
      {:ok, %{status: 200, body: %{"results" => [%{"id" => id} | _]}}} ->
        {:ok, id}

      _ ->
        case Req.post("#{base}/crm/v3/objects/contacts",
          json: %{"properties" => %{"phone" => contact.phone, "firstname" => contact.name, "email" => contact.email || ""}},
          headers: [{"Authorization", "Bearer #{api_key}"}]
        ) do
          {:ok, %{status: 201, body: %{"id" => id}}} -> {:ok, id}
          other -> {:error, "HubSpot contact failed: #{inspect(other)}"}
        end
    end
  end

  defp create_hubspot_engagement(base, api_key, call, contact_id) do
    engagement = %{
      "engagement" => %{
        "active" => false,
        "type" => "CALL",
        "timestamp" => DateTime.to_unix(call.initiated_at || DateTime.utc_now(), :millisecond)
      },
      "associations" => %{
        "contactIds" => [contact_id]
      },
      "metadata" => %{
        "status" => "COMPLETED",
        "durationMilliseconds" => (call.duration_seconds || 0) * 1000,
        "body" => call.summary || "AI Voice Agent call",
        "direction" => if(call.direction == "inbound", do: "INBOUND", else: "OUTBOUND")
      }
    }

    case Req.post("#{base}/engagements/v1/engagements",
      json: engagement,
      headers: [{"Authorization", "Bearer #{api_key}"}]
    ) do
      {:ok, %{status: 200, body: %{"engagement" => %{"id" => id}}}} -> {:ok, id}
      other -> {:error, "HubSpot engagement failed: #{inspect(other)}"}
    end
  end
end
