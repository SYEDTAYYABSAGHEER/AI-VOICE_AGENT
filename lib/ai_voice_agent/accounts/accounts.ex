defmodule AiVoiceAgent.Accounts do
  @moduledoc """
  Accounts context: manages Organizations and Users.
  """
  import Ecto.Query
  alias AiVoiceAgent.Repo
  alias AiVoiceAgent.Accounts.{Organization, User}

  # --- Organizations ---

  def get_organization!(id), do: Repo.get!(Organization, id)

  def create_organization(attrs) do
    %Organization{}
    |> Organization.changeset(attrs)
    |> Repo.insert()
  end

  def update_organization(%Organization{} = org, attrs) do
    org |> Organization.changeset(attrs) |> Repo.update()
  end

  # --- Users ---

  def get_user!(id), do: Repo.get!(User, id)
  def get_user_by_email(email), do: Repo.get_by(User, email: String.downcase(email))

  def create_user(attrs) do
    %User{}
    |> User.changeset(attrs)
    |> Repo.insert()
  end

  def authenticate_user(email, password) do
    user = get_user_by_email(email)
    cond do
      user && Bcrypt.verify_pass(password, user.password_hash) ->
        {:ok, user}
      user ->
        {:error, :invalid_password}
      true ->
        Bcrypt.no_user_verify()
        {:error, :not_found}
    end
  end

  def update_last_login(%User{} = user) do
    user
    |> Ecto.Changeset.change(last_login_at: DateTime.utc_now() |> DateTime.truncate(:second))
    |> Repo.update()
  end

  def list_users_for_org(org_id) do
    User |> where([u], u.organization_id == ^org_id) |> Repo.all()
  end
end

defmodule AiVoiceAgent.Accounts.Organization do
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  schema "organizations" do
    field :name, :string
    field :slug, :string
    field :plan, :string, default: "starter"
    field :settings, :map, default: %{}
    field :credits_balance, :integer, default: 1000
    field :is_active, :boolean, default: true
    has_many :users, AiVoiceAgent.Accounts.User
    has_many :voice_agents, AiVoiceAgent.Agents.VoiceAgent
    timestamps()
  end

  def changeset(org, attrs) do
    org
    |> cast(attrs, [:name, :slug, :plan, :settings, :credits_balance, :is_active])
    |> validate_required([:name, :slug])
    |> unique_constraint(:slug)
    |> validate_length(:name, min: 2, max: 100)
  end
end

defmodule AiVoiceAgent.Accounts.User do
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  schema "users" do
    field :email, :string
    field :password, :string, virtual: true
    field :password_hash, :string
    field :name, :string
    field :role, :string, default: "member"
    field :is_active, :boolean, default: true
    field :last_login_at, :utc_datetime
    belongs_to :organization, AiVoiceAgent.Accounts.Organization
    timestamps()
  end

  def changeset(user, attrs) do
    user
    |> cast(attrs, [:email, :password, :name, :role, :organization_id, :is_active])
    |> validate_required([:email, :password, :organization_id])
    |> validate_format(:email, ~r/@/)
    |> validate_length(:password, min: 8)
    |> unique_constraint(:email)
    |> put_password_hash()
  end

  defp put_password_hash(%Ecto.Changeset{valid?: true, changes: %{password: pw}} = cs) do
    change(cs, password_hash: Bcrypt.hash_pwd_salt(pw))
  end
  defp put_password_hash(cs), do: cs
end
