defmodule AiVoiceAgent.Auth.Guardian do
  use Guardian, otp_app: :ai_voice_agent

  alias AiVoiceAgent.Accounts

  def subject_for_token(%{id: id}, _claims), do: {:ok, to_string(id)}
  def subject_for_token(_, _), do: {:error, :reason_for_error}

  def resource_from_claims(%{"sub" => id}) do
    try do
      resource = Accounts.get_user!(id)
      {:ok, resource}
    rescue
      Ecto.NoResultsError -> {:error, :resource_not_found}
    end
  end
end

defmodule AiVoiceAgent.Auth.Pipeline do
  use Guardian.Plug.Pipeline,
    otp_app: :ai_voice_agent,
    module: AiVoiceAgent.Auth.Guardian,
    error_handler: AiVoiceAgent.Auth.ErrorHandler

  plug Guardian.Plug.VerifyHeader, claims: %{"typ" => "access"}
  plug Guardian.Plug.LoadResource, allow_blank: true
end

defmodule AiVoiceAgent.Auth.ErrorHandler do
  import Plug.Conn

  @behaviour Guardian.Plug.ErrorHandler

  @impl Guardian.Plug.ErrorHandler
  def auth_error(conn, {type, _reason}, _opts) do
    conn
    |> put_resp_content_type("application/json")
    |> send_resp(401, Jason.encode!(%{error: to_string(type)}))
    |> halt()
  end
end
