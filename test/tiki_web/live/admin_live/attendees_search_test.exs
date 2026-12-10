defmodule TikiWeb.AdminLive.AttendeesSearchTest do
  use TikiWeb.ConnCase

  import Phoenix.LiveViewTest
  import Tiki.FormsFixtures

  alias TikiWeb.FormsLiveHelpers

  setup :register_and_log_in_user

  setup %{conn: conn, user: user} do
    {order, _form} = paid_order_fixture([], 2)
    [named, other] = order.tickets

    {:ok, _} =
      Tiki.Forms.save_response(
        Tiki.Orders.get_ticket!(named.id),
        response_params(%{}, %{"attendee_name" => "Greta Garbo", "attendee_email" => "g@g.se"})
      )

    event = Tiki.Events.get_event!(order.event_id)

    %{
      event: event,
      named: named,
      other: other,
      conn: FormsLiveHelpers.as_team_admin(conn, user, event)
    }
  end

  test "searching filters the list by attendee name", ctx do
    {:ok, view, _html} = live(ctx.conn, ~p"/admin/events/#{ctx.event}/attendees")

    assert has_element?(view, "#tickets-#{ctx.named.id}")
    assert has_element?(view, "#tickets-#{ctx.other.id}")

    view |> form("#attendee-search", %{query: "Garbo"}) |> render_change()

    assert has_element?(view, "#tickets-#{ctx.named.id}")
    refute has_element?(view, "#tickets-#{ctx.other.id}")

    view |> form("#attendee-search", %{query: ""}) |> render_change()
    assert has_element?(view, "#tickets-#{ctx.other.id}")
  end
end
