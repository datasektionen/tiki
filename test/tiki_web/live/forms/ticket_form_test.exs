defmodule TikiWeb.Forms.TicketFormTest do
  use TikiWeb.ConnCase

  import Phoenix.LiveViewTest
  import Tiki.FormsFixtures

  setup :register_and_log_in_user

  defp q(name, opts \\ []),
    do: Map.merge(%{name: name, name_sv: name, type: "text"}, Map.new(opts))

  defp input_names(view) do
    view
    |> render()
    |> LazyHTML.from_fragment()
    |> LazyHTML.query(~s|#ticket-form input[name^="form_response["]|)
    |> LazyHTML.attribute("name")
  end

  test "shows only active questions, in position order", %{conn: conn} do
    {ticket, form} = ticket_with_form_fixture([q("c"), q("a"), q("gone"), q("b")])
    [c, a, gone, b] = form.questions
    archive_question!(gone)

    {:ok, view, _html} = live(conn, ~p"/tickets/#{ticket}/form")

    assert input_names(view) == for(question <- [c, a, b], do: "form_response[#{question.id}]")
    refute has_element?(view, ~s|input[name="form_response[#{gone.id}]"]|)
  end

  test "can be submitted when an archived question was required", %{conn: conn} do
    {ticket, form} = ticket_with_form_fixture([q("old", required: true), q("current")])
    [old, current] = form.questions
    archive_question!(old)

    {:ok, view, _html} = live(conn, ~p"/tickets/#{ticket}/form")

    view
    |> form("#ticket-form", form_response: %{"#{current.id}" => "hello"})
    |> render_submit()

    assert_redirect(view)

    assert [%{question_id: id}] =
             Tiki.Repo.get_by!(Tiki.Forms.Response, ticket_id: ticket.id)
             |> Tiki.Repo.preload(:question_responses)
             |> Map.fetch!(:question_responses)

    assert id == current.id
  end

  test "the ticket page lists answers in order and hides archived questions", %{conn: conn} do
    {ticket, form} = ticket_with_form_fixture([q("first"), q("second"), q("third")])
    [first, second, third] = form.questions

    {:ok, _} =
      Tiki.Forms.submit_response(form.id, ticket.id, %{
        "#{third.id}" => "3",
        "#{first.id}" => "1",
        "#{second.id}" => "2"
      })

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
