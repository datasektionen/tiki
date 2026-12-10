defmodule TikiWeb.OrderLive.ShowTest do
  use TikiWeb.ConnCase

  import Phoenix.LiveViewTest
  import Tiki.FormsFixtures

  defp q(name, opts \\ []),
    do: Map.merge(%{name: name, name_sv: name, type: "text"}, Map.new(opts))

  test "asks to confirm details when the form has no required questions", %{conn: conn} do
    {ticket, _form} = ticket_with_form_fixture([q("Song")])

    {:ok, view, _html} = live(conn, ~p"/orders/#{ticket.order_id}")

    assert has_element?(view, "#ticket-details-required-#{ticket.id}", "Confirm attendee details")
    refute has_element?(view, "#ticket-details-required-#{ticket.id}", "You need to fill in")
  end

  test "warns when the form has a required question", %{conn: conn} do
    {ticket, _form} = ticket_with_form_fixture([q("Song", required: true)])

    {:ok, view, _html} = live(conn, ~p"/orders/#{ticket.order_id}")

    assert has_element?(view, "#ticket-details-required-#{ticket.id}", "You need to fill in")
  end

  test "shows no prompt once the ticket has a response", %{conn: conn} do
    {ticket, form} = ticket_with_form_fixture([q("Song", required: true)])
    [song] = form.questions
    {:ok, _} = Tiki.Forms.save_response(ticket, response_params(%{song.id => "Helan går"}))

    {:ok, view, _html} = live(conn, ~p"/orders/#{ticket.order_id}")

    refute has_element?(view, "#ticket-details-prompt-#{ticket.id}")
  end
end
