defmodule Tiki.Repo.Migrations.DropFormQuestionResponses do
  use Ecto.Migration

  # The answers were moved into form_responses.answers by
  # 20261209140000_forms_embedded_answers and have been verified in production.
  # The rollback only recreates the empty table: its data is gone.
  def up do
    drop table(:form_question_responses)
  end

  def down do
    create table(:form_question_responses) do
      add :answer, :string
      add :multi_answer, {:array, :string}
      add :response_id, references(:form_responses, on_delete: :delete_all)
      add :question_id, references(:form_questions, on_delete: :delete_all)

      timestamps()
    end

    create index(:form_question_responses, [:response_id])
    create index(:form_question_responses, [:question_id])
  end
end
