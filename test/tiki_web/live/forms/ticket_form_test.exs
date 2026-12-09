defmodule TikiWeb.Forms.TicketFormTest do
  use TikiWeb.ConnCase

  import Phoenix.LiveViewTest
  import Tiki.FormsFixtures

  setup :register_and_log_in_user

  defp q(name, opts \\ []),
    do: Map.merge(%{name: name, name_sv: name, type: "text"}, Map.new(opts))

  defp rendered_question_ids(view) do
    view
    |> render()
    |> LazyHTML.from_fragment()
    |> LazyHTML.query(~s|#ticket-form input[name$="[question_id]"]|)
    |> LazyHTML.attribute("value")
  end

  defp answers(index, value), do: %{"#{index}" => %{values: List.wrap(value)}}

  test "pre-fills name and email from the order's user", %{conn: conn} do
    {ticket, _form} = ticket_with_form_fixture([])
    user = Tiki.Repo.preload(ticket, order: :user).order.user

    {:ok, view, _html} = live(conn, ~p"/tickets/#{ticket}/form")

    assert has_element?(view, ~s|input[name="form_response[attendee_name]"]|)

    assert has_element?(
             view,
             ~s|input[name="form_response[attendee_email]"][value="#{user.email}"]|
           )
  end

  test "shows only active questions, in position order", %{conn: conn} do
    {ticket, form} = ticket_with_form_fixture([q("c"), q("a"), q("gone"), q("b")])
    [c, a, gone, b] = form.questions
    archive_question!(gone)

    {:ok, view, _html} = live(conn, ~p"/tickets/#{ticket}/form")

    assert rendered_question_ids(view) == for(question <- [c, a, b], do: "#{question.id}")
    refute has_element?(view, "#question-#{gone.id}")
  end

  test "can be submitted when an archived question was required", %{conn: conn} do
    {ticket, form} = ticket_with_form_fixture([q("old", required: true), q("current")])
    [old, current] = form.questions
    archive_question!(old)

    {:ok, view, _html} = live(conn, ~p"/tickets/#{ticket}/form")

    view
    |> form("#ticket-form", form_response: %{attendee_name: "Kim", answers: answers(0, "hello")})
    |> render_submit()

    assert_redirect(view)

    response = Tiki.Repo.get_by!(Tiki.Forms.Response, ticket_id: ticket.id)
    assert [%{question_id: id, values: ["hello"]}] = response.answers
    assert id == current.id
  end

  test "shows validation errors and does not save", %{conn: conn} do
    {ticket, form} = ticket_with_form_fixture([q("needed", required: true)])
    [needed] = form.questions

    {:ok, view, _html} = live(conn, ~p"/tickets/#{ticket}/form")

    view
    |> form("#ticket-form", form_response: %{attendee_name: "", answers: answers(0, "")})
    |> render_submit()

    assert has_element?(view, "#question-#{needed.id} p")
    assert has_element?(view, "#ticket-form")
    refute Tiki.Repo.get_by(Tiki.Forms.Response, ticket_id: ticket.id)
  end

  test "a required select has a blank prompt and rejects it", %{conn: conn} do
    {ticket, form} =
      ticket_with_form_fixture([
        q("pick",
          type: "select",
          required: true,
          options: [%{label: "Yes", label_sv: "Ja"}, %{label: "No", label_sv: "Nej"}]
        )
      ])

    [pick] = form.questions

    {:ok, view, _html} = live(conn, ~p"/tickets/#{ticket}/form")

    assert has_element?(view, ~s|#question-#{pick.id} select option[value=""]|)

    view
    |> form("#ticket-form", form_response: %{answers: answers(0, "")})
    |> render_submit()

    assert has_element?(view, "#question-#{pick.id} p")
    refute Tiki.Repo.get_by(Tiki.Forms.Response, ticket_id: ticket.id)
  end

  test "saves, and shows the saved values when reopened", %{conn: conn} do
    {ticket, form} = ticket_with_form_fixture([q("a")])
    [a] = form.questions

    {:ok, view, _html} = live(conn, ~p"/tickets/#{ticket}/form")

    view
    |> form("#ticket-form",
      form_response: %{attendee_name: "Kim Doe", answers: answers(0, "hello")}
    )
    |> render_submit()

    assert_redirect(view)

    {:ok, view, _html} = live(conn, ~p"/tickets/#{ticket}/form")
    assert has_element?(view, ~s|input[name="form_response[attendee_name]"][value="Kim Doe"]|)
    assert has_element?(view, ~s|#question-#{a.id} input[value="hello"]|)
  end

  test "the ticket page lists answers in order and hides archived questions", %{conn: conn} do
    {ticket, form} = ticket_with_form_fixture([q("first"), q("second"), q("third")])
    [first, second, third] = form.questions

    {:ok, _} =
      Tiki.Forms.save_response(
        ticket,
        response_params(%{third.id => "3", first.id => "1", second.id => "2"})
      )

    archive_question!(second)

    {:ok, view, _html} = live(conn, ~p"/tickets/#{ticket}")

    names =
      view
      |> render()
      |> LazyHTML.from_fragment()
      |> LazyHTML.query("#ticket-information dt")
      |> LazyHTML.text()

    assert String.contains?(names, "first")
    assert String.contains?(names, "third")
    refute String.contains?(names, "second")
    assert :binary.match(names, "first") < :binary.match(names, "third")
  end
end
