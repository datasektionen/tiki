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
      TikiWeb.LiveHelpers.time_to_string(Tiki.Forms.anonymization_date(event), locale: "en_SE")

    {:ok, view, _html} =
      live(conn, ~p"/admin/events/#{event}/attendees/form-answers") |> follow_redirect(conn)

    assert has_element?(view, "#anonymization-notice", "Answers will be anonymised on #{date}.")

    event =
      event
      |> Ecto.Changeset.change(start_time: ~U[2024-01-01 18:00:00Z], end_time: nil)
      |> Tiki.Repo.update!()

    date =
      TikiWeb.LiveHelpers.time_to_string(Tiki.Forms.anonymization_date(event), locale: "en_SE")

    {:ok, view, _html} =
      live(conn, ~p"/admin/events/#{event}/attendees/form-answers") |> follow_redirect(conn)

    assert has_element?(view, "#anonymization-notice", "Answers anonymised on #{date}.")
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
end
