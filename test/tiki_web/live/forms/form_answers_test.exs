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
