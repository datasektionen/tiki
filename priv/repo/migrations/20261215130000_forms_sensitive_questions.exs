defmodule Tiki.Repo.Migrations.FormsSensitiveQuestions do
  use Ecto.Migration

  def change do
    alter table(:form_questions) do
      add :sensitive, :boolean, null: false, default: false
      add :purpose, :text
      add :purpose_sv, :text
    end
  end
end
