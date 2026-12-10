defmodule Tiki.Repo.Migrations.FormsEmbeddedAnswers do
  use Ecto.Migration

  # Moves answers from form_question_responses into form_responses.answers (jsonb)
  # and attendee name/email into their own columns. form_question_responses is
  # left untouched so this can be rolled back; it is dropped in a later cleanup.
  def up do
    alter table(:form_responses) do
      add :answers, :jsonb, null: false, default: fragment("'[]'::jsonb")
      add :attendee_name, :text
      add :attendee_email, :text
    end

    flush()

    Enum.each(backfill_statements(), &execute/1)
  end

  @doc """
  The SQL that fills the new columns from form_question_responses, in order. Public
  so that test/tiki/forms_migration_test.exs can run it against legacy rows. Runs in
  the migration's transaction (the temp table is dropped on commit).
  """
  def backfill_statements do
    [
      # The attendee name/email of a form is its first attendee_name / email question.
      """
      CREATE TEMP TABLE primary_attendee_questions ON COMMIT DROP AS
      SELECT DISTINCT ON (form_id, type) id, form_id, type
      FROM form_questions
      WHERE type IN ('attendee_name', 'email')
      ORDER BY form_id, type, position, id
      """,
      """
      UPDATE form_responses r SET
        attendee_name = (
          SELECT NULLIF(btrim(qr.answer), '') FROM form_question_responses qr
          JOIN primary_attendee_questions p ON p.id = qr.question_id
          WHERE qr.response_id = r.id AND p.type = 'attendee_name' LIMIT 1),
        attendee_email = (
          SELECT NULLIF(btrim(qr.answer), '') FROM form_question_responses qr
          JOIN primary_attendee_questions p ON p.id = qr.question_id
          WHERE qr.response_id = r.id AND p.type = 'email' LIMIT 1)
      """,
      # Everything else becomes an embedded answer. Select values are converted to
      # option ids when the text matches the English or Swedish label; values that
      # match nothing are kept as raw text.
      """
      UPDATE form_responses r SET answers = sub.answers FROM (
        SELECT qr.response_id, jsonb_agg(jsonb_build_object(
          'question_id', qr.question_id,
          'values', CASE
            WHEN q.type IN ('select', 'multi_select') THEN (
              SELECT COALESCE(jsonb_agg(COALESCE(
                (SELECT o->>'id' FROM jsonb_array_elements(q.options) o
                 WHERE o->>'label' = v OR o->>'label_sv' = v LIMIT 1), v)), '[]'::jsonb)
              FROM unnest(COALESCE(qr.multi_answer, ARRAY[qr.answer])) v
              WHERE v IS NOT NULL AND v <> '')
            WHEN COALESCE(qr.answer, '') = '' THEN '[]'::jsonb
            ELSE jsonb_build_array(qr.answer) END
        ) ORDER BY q.position, q.id) AS answers
        FROM form_question_responses qr
        JOIN form_questions q ON q.id = qr.question_id
        WHERE q.id NOT IN (SELECT id FROM primary_attendee_questions)
        GROUP BY qr.response_id) sub
      WHERE sub.response_id = r.id
      """,
      """
      UPDATE form_questions SET archived_at = now()
      WHERE id IN (SELECT id FROM primary_attendee_questions) AND archived_at IS NULL
      """
    ]
  end

  def down do
    alter table(:form_responses) do
      remove :answers
      remove :attendee_name
      remove :attendee_email
    end
  end
end
