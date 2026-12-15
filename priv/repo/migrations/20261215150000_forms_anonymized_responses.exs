defmodule Tiki.Repo.Migrations.FormsAnonymizedResponses do
  use Ecto.Migration

  def change do
    alter table(:form_responses) do
      add :anonymized_at, :utc_datetime
    end
  end
end
