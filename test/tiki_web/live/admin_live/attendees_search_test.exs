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

    # a ticket of another ticket type in the same event
    batch = Tiki.TicketsFixtures.ticket_batch_fixture(%{event: event})
    vip = Tiki.TicketsFixtures.ticket_type_fixture(%{ticket_batch_id: batch.id})
    vip_order = Tiki.OrdersFixtures.order_fixture(%{event_id: event.id, status: :paid})

    vip_ticket =
      Tiki.OrdersFixtures.ticket_fixture(%{order_id: vip_order.id, ticket_type_id: vip.id})

    %{
      event: event,
      named: named,
      other: other,
      vip: vip,
      vip_ticket: vip_ticket,
      conn: FormsLiveHelpers.as_team_admin(conn, user, event)
    }
  end

  test "searching filters the list by attendee name, in the URL", ctx do
    {:ok, view, _html} = live(ctx.conn, ~p"/admin/events/#{ctx.event}/attendees")

    assert has_element?(view, "#tickets-#{ctx.named.id}")
    assert has_element?(view, "#tickets-#{ctx.other.id}")

    view |> form("#attendee-search", %{q: "Garbo"}) |> render_change()

    assert_patch(view, ~p"/admin/events/#{ctx.event}/attendees?q=Garbo")
    assert has_element?(view, "#tickets-#{ctx.named.id}")
    refute has_element?(view, "#tickets-#{ctx.other.id}")
    assert has_element?(view, ~s|#attendee-count[data-count="1"]|)

    # the detail page keeps the search for the way back
    assert has_element?(
             view,
             ~s|#tickets-#{ctx.named.id} a[href="/admin/events/#{ctx.event.id}/attendees/#{ctx.named.id}?q=Garbo"]|
           )
  end

  test "the ticket type picker filters by ticket type", ctx do
    {:ok, view, _html} = live(ctx.conn, ~p"/admin/events/#{ctx.event}/attendees")

    view
    |> form("#attendee-search", %{ticket_type: ["", ctx.vip.id]})
    |> render_change()

    assert_patch(view, ~p"/admin/events/#{ctx.event}/attendees?ticket_type=#{ctx.vip.id}")
    assert has_element?(view, "#tickets-#{ctx.vip_ticket.id}")
    refute has_element?(view, "#tickets-#{ctx.named.id}")
    assert has_element?(view, ~s|#ticket-types input[value="#{ctx.vip.id}"][checked]|)
  end

  test "new purchases wait behind a button instead of moving the list", ctx do
    {:ok, view, _html} = live(ctx.conn, ~p"/admin/events/#{ctx.event}/attendees")

    order = Tiki.OrdersFixtures.order_fixture(%{event_id: ctx.event.id, status: :paid})
    new = Tiki.OrdersFixtures.ticket_fixture(%{order_id: order.id, ticket_type_id: ctx.vip.id})
    send(view.pid, {:order_confirmed, %{order | tickets: [new]}})

    assert has_element?(view, "#show-new-tickets")
    refute has_element?(view, "#tickets-#{new.id}")

    view |> element("#show-new-tickets") |> render_click()

    assert has_element?(view, "#tickets-#{new.id}")
    refute has_element?(view, "#show-new-tickets")
  end

  test "check-in only updates rows on the page when someone checks in elsewhere", ctx do
    {:ok, view, _html} =
      live(ctx.conn, ~p"/admin/events/#{ctx.event}/check-in?ticket_type=#{ctx.vip.id}")

    {:ok, _} = Tiki.Orders.toggle_check_in(ctx.event.id, ctx.named.id)
    {:ok, _} = Tiki.Orders.toggle_check_in(ctx.event.id, ctx.vip_ticket.id)

    assert has_element?(view, "#tickets-#{ctx.vip_ticket.id} input[checked]")
    refute has_element?(view, "#tickets-#{ctx.named.id}")
  end

  test "check-in searches and filters in the URL", ctx do
    {:ok, view, _html} =
      live(ctx.conn, ~p"/admin/events/#{ctx.event}/check-in?ticket_type=#{ctx.vip.id}")

    assert has_element?(view, "#tickets-#{ctx.vip_ticket.id}")
    refute has_element?(view, "#tickets-#{ctx.named.id}")

    view
    |> form("#check-in-search", %{q: "Garbo", ticket_type: [""]})
    |> render_change()

    assert_patch(view, ~p"/admin/events/#{ctx.event}/check-in?q=Garbo")
    assert has_element?(view, "#tickets-#{ctx.named.id}")
    refute has_element?(view, "#tickets-#{ctx.vip_ticket.id}")
  end
end
