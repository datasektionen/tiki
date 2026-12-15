defmodule Tiki.Repo.Migrations.FormsSensitiveConsent do
  use Ecto.Migration

  def change do
    alter table(:form_responses) do
      add :sensitive_consent_at, :utc_datetime
    end
  end
end
