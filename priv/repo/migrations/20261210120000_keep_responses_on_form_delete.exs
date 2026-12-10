defmodule Tiki.Repo.Migrations.KeepResponsesOnFormDelete do
  use Ecto.Migration

  # Deleting a form used to cascade to all its responses. Responses now block
  # the delete instead.
  def up do
    execute "ALTER TABLE form_responses DROP CONSTRAINT form_responses_form_id_fkey"

    alter table(:form_responses) do
      modify :form_id, references(:forms, on_delete: :nothing)
    end
  end

  def down do
    execute "ALTER TABLE form_responses DROP CONSTRAINT form_responses_form_id_fkey"

    alter table(:form_responses) do
      modify :form_id, references(:forms, on_delete: :delete_all)
    end
  end
end
