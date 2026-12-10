defmodule TikiWeb.OrderLive.TicketTest do
  use TikiWeb.ConnCase

  import Phoenix.LiveViewTest
  import Tiki.FormsFixtures

  defp q(name, opts \\ []),
    do: Map.merge(%{name: name, name_sv: name, type: "text"}, Map.new(opts))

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
