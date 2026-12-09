defmodule Tiki.Repo.Migrations.FormsSchemaGroundwork do
  use Ecto.Migration

  def up do
    # One response per ticket. Keep the most recently updated response
    execute """
    DO $$
    DECLARE removed integer;
    BEGIN
      WITH ranked AS (
        SELECT id,
               row_number() OVER (PARTITION BY ticket_id ORDER BY updated_at DESC, id DESC) AS rn
        FROM form_responses
      ),
      deleted AS (
        DELETE FROM form_responses fr USING ranked
        WHERE fr.id = ranked.id AND ranked.rn > 1
        RETURNING fr.id
      )
      SELECT count(*) INTO removed FROM deleted;

      RAISE NOTICE 'Removed % duplicate form_responses', removed;
    END $$;
    """

    # Replaces the plain index from add_forms.
    drop index(:form_responses, [:ticket_id])
    create unique_index(:form_responses, [:ticket_id])

    # Add question ordering and archiving.
    alter table(:form_questions) do
      add :position, :integer
      add :archived_at, :utc_datetime
    end

    execute """
    UPDATE form_questions q SET position = s.rn
    FROM (
      SELECT id, row_number() OVER (PARTITION BY form_id ORDER BY id) - 1 AS rn
      FROM form_questions
    ) s
    WHERE s.id = q.id
    """

    alter table(:form_questions) do
      modify :position, :integer, null: false, default: 0
    end

    # Deleting an event's default form should unset it instead of failing.
    execute "ALTER TABLE events DROP CONSTRAINT events_default_form_id_fkey"

    alter table(:events) do
      modify :default_form_id, references(:forms, on_delete: :nilify_all)
    end
  end

  def down do
    execute "ALTER TABLE events DROP CONSTRAINT events_default_form_id_fkey"

    alter table(:events) do
      modify :default_form_id, references(:forms)
    end

    alter table(:form_questions) do
      remove :archived_at
      remove :position
    end

    drop unique_index(:form_responses, [:ticket_id])
    create index(:form_responses, [:ticket_id])
  end
end
