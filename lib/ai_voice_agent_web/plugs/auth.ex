defmodule AiVoiceAgentWeb.Plugs.JwtAuth do
  @moduledoc "JWT authentication plug for API routes."
  import Plug.Conn
  import Phoenix.Controller, only: [json: 2]
  alias AiVoiceAgent.Auth.Guardian

  def init(opts), do: opts

  def call(conn, _opts) do
    with ["Bearer " <> token] <- get_req_header(conn, "authorization"),
         {:ok, claims} <- Guardian.decode_and_verify(token),
         {:ok, user} <- Guardian.resource_from_claims(claims) do
      conn
      |> assign(:current_user, user)
      |> assign(:current_organization_id, user.organization_id)
    else
      _ ->
        conn
        |> put_status(:unauthorized)
        |> json(%{error: "Invalid or missing authentication token"})
        |> halt()
    end
  end
end

defmodule AiVoiceAgentWeb.Plugs.ApiAuth do
  @moduledoc "API key authentication plug."
  import Plug.Conn
  import Phoenix.Controller, only: [json: 2]
  alias AiVoiceAgent.Accounts

  def init(opts), do: opts

  def call(conn, _opts) do
    api_key = get_api_key(conn)

    cond do
      is_nil(api_key) ->
        unauthorized(conn, "API key required")

      true ->
        case Accounts.verify_api_key(api_key) do
          {:ok, org} ->
            conn
            |> assign(:current_organization_id, org.id)
            |> assign(:current_organization, org)

          {:error, :invalid} ->
            unauthorized(conn, "Invalid API key")

          {:error, :expired} ->
            unauthorized(conn, "API key expired")
        end
    end
  end

  defp get_api_key(conn) do
    case get_req_header(conn, "x-api-key") do
      [key | _] -> key
      [] ->
        case get_req_header(conn, "authorization") do
          ["Bearer " <> key | _] -> key
          _ -> conn.params["api_key"]
        end
    end
  end

  defp unauthorized(conn, message) do
    conn
    |> put_status(:unauthorized)
    |> json(%{error: message})
    |> halt()
  end
end

defmodule AiVoiceAgentWeb.Plugs.TwilioSignature do
  @moduledoc "Validates Twilio request signatures to prevent spoofing."
  import Plug.Conn
  import Phoenix.Controller, only: [json: 2]
  alias AiVoiceAgent.Services.TwilioService
  require Logger

  def init(opts), do: opts

  def call(conn, _opts) do
    if Application.get_env(:ai_voice_agent, :env) == :dev do
      # Skip signature validation in dev
      conn
    else
      signature = get_req_header(conn, "x-twilio-signature") |> List.first()
      auth_token = TwilioService.config()[:auth_token]
      url = "#{AiVoiceAgentWeb.Endpoint.url()}#{conn.request_path}"

      if TwilioService.verify_signature(url, conn.body_params, signature, auth_token) do
        conn
      else
        Logger.warning("Invalid Twilio signature from #{conn.remote_ip |> :inet.ntoa() |> to_string()}")
        conn
        |> put_status(:forbidden)
        |> json(%{error: "Invalid signature"})
        |> halt()
      end
    end
  end
end

defmodule AiVoiceAgentWeb.Plugs.Auth do
  @moduledoc "Session-based auth helpers for browser routes."
  import Plug.Conn
  import Phoenix.Controller
  alias AiVoiceAgent.Accounts

  def fetch_current_user(conn, _opts) do
    user_id = get_session(conn, :user_id)

    cond do
      user_id == nil -> assign(conn, :current_user, nil)
      user = Accounts.get_user(user_id) -> assign(conn, :current_user, user)
      true -> assign(conn, :current_user, nil)
    end
  end

  def require_authenticated_user(conn, _opts) do
    if conn.assigns[:current_user] do
      conn
    else
      conn
      |> put_flash(:error, "You must log in to access this page.")
      |> redirect(to: "/login")
      |> halt()
    end
  end
end

defmodule AiVoiceAgent.Auth.Guardian do
  use Guardian, otp_app: :ai_voice_agent
  alias AiVoiceAgent.Accounts

  def subject_for_token(user, _claims), do: {:ok, to_string(user.id)}

  def resource_from_claims(%{"sub" => id}) do
    case Accounts.get_user(id) do
      nil -> {:error, :not_found}
      user -> {:ok, user}
    end
  end
end
