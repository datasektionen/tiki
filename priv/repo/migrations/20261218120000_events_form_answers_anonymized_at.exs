defmodule Tiki.Repo.Migrations.EventsFormAnswersAnonymizedAt do
  use Ecto.Migration

  def change do
    alter table(:events) do
      add :form_answers_anonymized_at, :utc_datetime
    end
  end
end
