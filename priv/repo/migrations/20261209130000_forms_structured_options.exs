defmodule Tiki.Repo.Migrations.FormsStructuredOptions do
  use Ecto.Migration

  def up do
    alter table(:form_questions) do
      add :options_new, :jsonb
    end

    execute """
    UPDATE form_questions q SET options_new = (
      SELECT COALESCE(jsonb_agg(jsonb_build_object('id', gen_random_uuid(), 'label', en.label,
               'label_sv', COALESCE(NULLIF(sv.label, ''), en.label)) ORDER BY en.idx), '[]'::jsonb)
      FROM unnest(q.options) WITH ORDINALITY en(label, idx)
      LEFT JOIN unnest(q.options_sv) WITH ORDINALITY sv(label, idx) USING (idx)
      WHERE en.label IS NOT NULL AND en.label <> '')
    WHERE q.options IS NOT NULL
    """

    execute "UPDATE form_questions SET options_new = '[]'::jsonb WHERE options_new IS NULL"

    alter table(:form_questions) do
      remove :options
      remove :options_sv
    end

    rename table(:form_questions), :options_new, to: :options
  end

  def down do
    alter table(:form_questions) do
      add :options_old, {:array, :string}
      add :options_sv, {:array, :string}
    end

    execute """
    UPDATE form_questions q SET
      options_old = ARRAY(SELECT o->>'label' FROM jsonb_array_elements(q.options) WITH ORDINALITY t(o, i) ORDER BY i),
      options_sv = ARRAY(SELECT o->>'label_sv' FROM jsonb_array_elements(q.options) WITH ORDINALITY t(o, i) ORDER BY i)
    """

    alter table(:form_questions) do
      remove :options
    end

    rename table(:form_questions), :options_old, to: :options
  end
end
