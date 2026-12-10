defmodule Tiki.FormsMigrationTest do
  @moduledoc """
  Runs the backfill of the 20261209140000_forms_embedded_answers migration against
  legacy form_question_responses rows (the table stays until #49 drops it).
  """
  use Tiki.DataCase

  import Tiki.FormsFixtures

  alias Tiki.Forms.{Question, QuestionResponse, Response}

  @migration Tiki.Repo.Migrations.FormsEmbeddedAnswers

  setup_all do
    unless Code.ensure_loaded?(@migration) do
      Code.require_file("priv/repo/migrations/20261209140000_forms_embedded_answers.exs")
    end

    :ok
  end

  # apply/3: the migration module is loaded at runtime, not compiled with the app.
  defp backfill!, do: Enum.each(apply(@migration, :backfill_statements, []), &Repo.query!/1)

  # A legacy question type that the builder no longer allows.
  defp legacy_question!(form, type, name, position) do
    Repo.insert!(%Question{
      form_id: form.id,
      type: type,
      name: name,
      name_sv: name,
      position: position
    })
  end

  defp legacy_response!(form, answers) do
    ticket = Tiki.OrdersFixtures.ticket_fixture()
    response = Repo.insert!(%Response{form_id: form.id, ticket_id: ticket.id})

    for {question, value} <- answers do
      attrs = if is_list(value), do: %{multi_answer: value}, else: %{answer: value}

      Repo.insert!(
        struct(%QuestionResponse{response_id: response.id, question_id: question.id}, attrs)
      )
    end

    response
  end

  setup do
    form =
      form_fixture(%{
        questions: [
          %{name: "Diet", name_sv: "Kost", type: "text"},
          %{
            name: "Dinner?",
            name_sv: "Middag?",
            type: "select",
            options: [%{label: "Yes", label_sv: "Ja"}, %{label: "No", label_sv: "Nej"}]
          },
          %{
            name: "Interests",
            name_sv: "Intressen",
            type: "multi_select",
            options: [%{label: "Sports", label_sv: "Sport"}, %{label: "Music", label_sv: "Musik"}]
          }
        ]
      })
      |> Map.fetch!(:id)
      |> Tiki.Forms.get_form!()

    [diet, dinner, interests] = form.questions

    %{
      form: form,
      diet: diet,
      dinner: dinner,
      interests: interests,
      name_q: legacy_question!(form, :attendee_name, "Name", 10),
      email_q: legacy_question!(form, :email, "Email", 11),
      other_email_q: legacy_question!(form, :email, "Invoice email", 12)
    }
  end

  test "moves name, email and answers into the response", ctx do
    [yes, _no] = ctx.dinner.options
    [sports, music] = ctx.interests.options

    response =
      legacy_response!(ctx.form, [
        {ctx.name_q, "Ada Lovelace"},
        {ctx.email_q, "ada@example.com"},
        {ctx.other_email_q, "invoices@example.com"},
        {ctx.diet, "Vegan"},
        {ctx.dinner, "Ja"},
        {ctx.interests, ["Sport", "Music", "Chess"]}
      ])

    backfill!()
    response = Repo.reload!(response)

    assert response.attendee_name == "Ada Lovelace"
    assert response.attendee_email == "ada@example.com"

    assert Enum.map(response.answers, &{&1.question_id, &1.values}) == [
             {ctx.diet.id, ["Vegan"]},
             {ctx.dinner.id, [yes.id]},
             {ctx.interests.id, [sports.id, music.id, "Chess"]},
             # only the first email question is the attendee email
             {ctx.other_email_q.id, ["invoices@example.com"]}
           ]
  end

  test "blank answers become empty values and blank names nil", ctx do
    response =
      legacy_response!(ctx.form, [
        {ctx.name_q, "   "},
        {ctx.diet, ""},
        {ctx.interests, []}
      ])

    backfill!()
    response = Repo.reload!(response)

    assert response.attendee_name == nil
    assert response.attendee_email == nil
    assert Enum.map(response.answers, & &1.values) == [[], []]
  end

  test "archives only the primary name and email questions", ctx do
    legacy_response!(ctx.form, [{ctx.name_q, "Ada"}])
    backfill!()

    assert Repo.reload!(ctx.name_q).archived_at
    assert Repo.reload!(ctx.email_q).archived_at
    refute Repo.reload!(ctx.other_email_q).archived_at
    refute Repo.reload!(ctx.diet).archived_at
  end

  test "\"Ja\" and \"Yes\" end up as the same option in the summary", ctx do
    legacy_response!(ctx.form, [{ctx.dinner, "Ja"}])
    legacy_response!(ctx.form, [{ctx.dinner, "Yes"}])
    legacy_response!(ctx.form, [{ctx.dinner, "Kanske"}])
    backfill!()

    summary = ctx.form.id |> Tiki.Forms.list_responses!() |> Tiki.Forms.summarize()

    assert Enum.sort(summary[ctx.dinner.id]) == [{"Kanske", 1}, {"Yes", 2}]
  end
end
