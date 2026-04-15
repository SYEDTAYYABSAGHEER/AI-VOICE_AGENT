defmodule AiVoiceAgent.Repo.Migrations.CreateAccounts do
  use Ecto.Migration

  def change do
    create table(:organizations, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :name, :string, null: false
      add :slug, :string, null: false
      add :plan, :string, default: "starter"
      add :settings, :map, default: %{}
      add :credits_balance, :integer, default: 1000
      add :is_active, :boolean, default: true
      timestamps()
    end
    create unique_index(:organizations, [:slug])

    create table(:users, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :organization_id, references(:organizations, type: :binary_id, on_delete: :delete_all), null: false
      add :email, :string, null: false
      add :password_hash, :string, null: false
      add :name, :string
      add :role, :string, default: "member"
      add :is_active, :boolean, default: true
      add :last_login_at, :utc_datetime
      timestamps()
    end
    create unique_index(:users, [:email])
    create index(:users, [:organization_id])

    create table(:guardian_tokens, primary_key: false) do
      add :jti, :string, primary_key: true
      add :aud, :string, null: false
      add :typ, :string
      add :iss, :string
      add :sub, :string
      add :exp, :bigint
      add :jwt, :text
      add :claims, :map
      timestamps()
    end
  end
end
