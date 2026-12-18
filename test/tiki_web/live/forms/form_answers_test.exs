defmodule TikiWeb.Forms.FormAnswersTest do
  use TikiWeb.ConnCase

  import Phoenix.LiveViewTest
  import Tiki.FormsFixtures

  alias TikiWeb.FormsLiveHelpers

  setup :register_and_log_in_user

  defp select_q do
    %{
      name: "Pick",
      name_sv: "Välj",
      type: "select",
      options: [%{label: "Yes", label_sv: "Ja"}, %{label: "No", label_sv: "Nej"}]
    }
  end

  test "renders for an event whose forms were all deleted", %{conn: conn, user: user} do
    event = Tiki.EventsFixtures.event_fixture()
    Tiki.Repo.delete_all(Ecto.assoc(event, :forms) |> Ecto.Query.exclude(:preload))
    conn = FormsLiveHelpers.as_team_admin(conn, user, event)

    {:ok, view, _html} = live(conn, ~p"/admin/events/#{event}/attendees/form-answers")

    assert has_element?(view, "#no-forms")
  end

  test "says when the answers will be or were anonymised", %{conn: conn, user: user} do
    event = Tiki.EventsFixtures.event_fixture()
    conn = FormsLiveHelpers.as_team_admin(conn, user, event)

    date =
      TikiWeb.LiveHelpers.date_to_string(Tiki.Forms.anonymization_date(event), locale: "en_SE")

    {:ok, view, _html} =
      live(conn, ~p"/admin/events/#{event}/attendees/form-answers") |> follow_redirect(conn)

    assert has_element?(view, "#anonymization-notice:not([data-anonymized])", date)

    event =
      event
      |> Ecto.Changeset.change(start_time: ~U[2024-01-01 18:00:00Z], end_time: nil)
      |> Tiki.Repo.update!()

    date =
      TikiWeb.LiveHelpers.date_to_string(Tiki.Forms.anonymization_date(event), locale: "en_SE")

    {:ok, view, _html} =
      live(conn, ~p"/admin/events/#{event}/attendees/form-answers") |> follow_redirect(conn)

    # past the date, but not anonymised yet
    assert has_element?(view, "#anonymization-notice:not([data-anonymized])", date)

    {:ok, _} = Tiki.Forms.anonymize_responses(event)
    event = Tiki.Events.get_event!(event.id)

    date =
      TikiWeb.LiveHelpers.date_to_string(event.form_answers_anonymized_at, locale: "en_SE")

    {:ok, view, _html} =
      live(conn, ~p"/admin/events/#{event}/attendees/form-answers") |> follow_redirect(conn)

    assert has_element?(view, "#anonymization-notice[data-anonymized]", date)
  end

  test "counts answers to the same option together", %{conn: conn, user: user} do
    {ticket, form} = ticket_with_form_fixture([select_q()])
    [question] = form.questions
    [yes, _no] = question.options
    {:ok, _} = Tiki.Forms.save_response(ticket, response_params(%{question.id => yes.id}))

    event = Tiki.Events.get_event!(form.event_id)
    conn = FormsLiveHelpers.as_team_admin(conn, user, event)

    {:ok, view, _html} =
      live(conn, ~p"/admin/events/#{event}/attendees/form-answers?form=#{form.id}")

    assert has_element?(view, "#question-#{question.id}")
    assert render(view) =~ "Yes"
  end

  test "each answer links to the attendees who gave it, until anonymised", %{
    conn: conn,
    user: user
  } do
    text_q = %{name: "Food", name_sv: "Mat", type: "text"}
    {ticket, form} = ticket_with_form_fixture([select_q(), text_q])
    [pick, food] = form.questions
    [yes, _no] = pick.options

    {:ok, _} =
      Tiki.Forms.save_response(ticket, response_params(%{pick.id => yes.id, food.id => "Vegan"}))

    event = Tiki.Events.get_event!(form.event_id)
    conn = FormsLiveHelpers.as_team_admin(conn, user, event)

    {:ok, view, _html} =
      live(conn, ~p"/admin/events/#{event}/attendees/form-answers?form=#{form.id}")

    # an option by its id, free text by the text
    for {question, value} <- [{pick, yes.id}, {food, "Vegan"}] do
      path = ~p"/admin/events/#{event}/attendees?#{%{answer: %{question.id => [value]}}}"
      assert has_element?(view, ~s|#question-#{question.id} a[href="#{path}"]|)
    end

    # not once anonymised
    event
    |> Ecto.Changeset.change(start_time: ~U[2024-01-01 18:00:00Z], end_time: nil)
    |> Tiki.Repo.update!()
    |> Tiki.Forms.anonymize_responses()

    {:ok, view, _html} =
      live(conn, ~p"/admin/events/#{event}/attendees/form-answers?form=#{form.id}")

    refute has_element?(view, "#question-#{pick.id} a")
  end

  test "shows the 15 most common answers, and how many more there are", %{
    conn: conn,
    user: user
  } do
    {_ticket, form} = ticket_with_form_fixture([%{name: "Food", name_sv: "Mat", type: "text"}])
    [food] = form.questions

    for i <- 1..17 do
      Tiki.Repo.insert!(%Tiki.Forms.Response{
        form_id: form.id,
        answers: [%Tiki.Forms.Answer{question_id: food.id, values: ["answer #{i}"]}]
      })
    end

    event = Tiki.Events.get_event!(form.event_id)
    conn = FormsLiveHelpers.as_team_admin(conn, user, event)

    {:ok, view, _html} =
      live(conn, ~p"/admin/events/#{event}/attendees/form-answers?form=#{form.id}")

    links =
      view |> render() |> LazyHTML.from_document() |> LazyHTML.query("#question-#{food.id} a")

    assert Enum.count(links) == 15

    assert has_element?(view, "#more-answers-#{food.id}", "2")
  end
end
