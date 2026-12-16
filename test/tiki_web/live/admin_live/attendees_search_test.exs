defmodule TikiWeb.AdminLive.AttendeesSearchTest do
  use TikiWeb.ConnCase

  import Phoenix.LiveViewTest
  import Tiki.FormsFixtures

  alias TikiWeb.FormsLiveHelpers

  setup :register_and_log_in_user

  # the ticket ids of the rows, in order
  defp row_ids(html) do
    Regex.scan(~r|id="tickets-([0-9a-f-]{36})"|, html, capture: :all_but_first)
    |> List.flatten()
  end

  setup %{conn: conn, user: user} do
    {order, form} = paid_order_fixture([%{name: "Food", name_sv: "Mat", type: "text"}], 2)
    [named, other] = order.tickets

    {:ok, _} =
      Tiki.Forms.save_response(
        Tiki.Orders.get_ticket!(named.id),
        response_params(%{hd(form.questions).id => "Vegan"}, %{
          "attendee_name" => "Greta Garbo",
          "attendee_email" => "g@g.se"
        })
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
      form: form,
      conn: FormsLiveHelpers.as_team_admin(conn, user, event)
    }
  end

  test "searching filters the list by attendee name", ctx do
    {:ok, view, _html} = live(ctx.conn, ~p"/admin/events/#{ctx.event}/attendees")

    assert has_element?(view, "#tickets-#{ctx.named.id}")
    assert has_element?(view, "#tickets-#{ctx.other.id}")

    view |> form("#attendee-search", %{q: "Garbo"}) |> render_change()

    assert has_element?(view, "#tickets-#{ctx.named.id}")
    refute has_element?(view, "#tickets-#{ctx.other.id}")

    # the detail page keeps the search for the way back
    assert has_element?(
             view,
             ~s|a#tickets-#{ctx.named.id}[href="/admin/events/#{ctx.event.id}/attendees/#{ctx.named.id}?q=Garbo"]|
           )
  end

  test "the ticket type picker filters by ticket type", ctx do
    {:ok, view, _html} = live(ctx.conn, ~p"/admin/events/#{ctx.event}/attendees")
    refute has_element?(view, "#ticket-types")

    view |> element("#add-ticket-type-filter") |> render_click()

    view
    |> form("#attendee-search", %{ticket_type: ["", ctx.vip.id]})
    |> render_change()

    assert has_element?(view, "#tickets-#{ctx.vip_ticket.id}")
    refute has_element?(view, "#tickets-#{ctx.named.id}")
    assert has_element?(view, ~s|#ticket-types input[value="#{ctx.vip.id}"][checked]|)
  end

  test "removing the ticket type chip removes its filter", ctx do
    {:ok, view, _html} =
      live(ctx.conn, ~p"/admin/events/#{ctx.event}/attendees?ticket_type=#{ctx.vip.id}")

    refute has_element?(view, "#tickets-#{ctx.named.id}")

    view |> element("#ticket-type-chip > button") |> render_click()

    assert has_element?(view, "#tickets-#{ctx.named.id}")
    refute has_element?(view, "#ticket-types")
  end

  test "filters from the filter menu, and removes them with their chip", ctx do
    {:ok, view, _html} = live(ctx.conn, ~p"/admin/events/#{ctx.event}/attendees")

    view |> element("#set-details-missing") |> render_click()

    assert has_element?(view, "#details-chip")
    assert has_element?(view, "#tickets-#{ctx.other.id}")
    refute has_element?(view, "#tickets-#{ctx.named.id}")

    view |> element("#details-chip button") |> render_click()

    refute has_element?(view, "#details-chip")
    assert has_element?(view, "#tickets-#{ctx.named.id}")
  end

  test "sorts by a column header: ascending, descending, then newest first", ctx do
    {:ok, view, _html} = live(ctx.conn, ~p"/admin/events/#{ctx.event}/attendees")
    # the VIP ticket was bought last
    assert hd(row_ids(render(view))) == ctx.vip_ticket.id

    header = ~s|[role=columnheader][data-column="purchased"] a|

    view |> element(header) |> render_click()
    assert List.last(row_ids(render(view))) == ctx.vip_ticket.id

    view |> element(header) |> render_click()
    assert hd(row_ids(render(view))) == ctx.vip_ticket.id
  end

  test "the column picker shows the form's questions as sortable columns", ctx do
    # (the fixture's ticket types are in other events)
    ctx.vip |> Ecto.Changeset.change(form_id: ctx.form.id) |> Tiki.Repo.update!()

    [question] =
      Tiki.Forms.list_event_questions(Tiki.FormsFixtures.manager_scope(ctx.event), ctx.event)

    column = ~s|[role=columnheader][data-column="q#{question.id}"]|

    {:ok, view, _html} = live(ctx.conn, ~p"/admin/events/#{ctx.event}/attendees")
    refute has_element?(view, column)

    view |> element(~s|#columns-panel a[href*="q#{question.id}"]|) |> render_click()
    assert has_element?(view, column)

    # and sorts by the answers
    view |> element("#{column} a") |> render_click()
    assert has_element?(view, ~s|#{column}[aria-sort="ascending"]|)
  end

  test "filters by a form answer from its chip, with how many gave each", ctx do
    # (the fixture's ticket types are in other events)
    ctx.vip |> Ecto.Changeset.change(form_id: ctx.form.id) |> Tiki.Repo.update!()
    [food] = ctx.form.questions
    chip = "#answer-#{food.id}"

    {:ok, view, _html} = live(ctx.conn, ~p"/admin/events/#{ctx.event}/attendees")
    view |> element("#add-answer-filter-#{food.id}") |> render_click()

    assert has_element?(view, ~s|#{chip} [data-option="vegan"]|, "1")

    view
    |> form("#attendee-search", %{answer: %{"#{food.id}" => ["", "vegan"]}})
    |> render_change()

    assert has_element?(view, "#tickets-#{ctx.named.id}")
    refute has_element?(view, "#tickets-#{ctx.other.id}")

    view |> element("#{chip} button[phx-click*=remove_filter]") |> render_click()

    refute has_element?(view, chip)
    assert has_element?(view, "#tickets-#{ctx.other.id}")
  end

  test "a row opens the ticket in a sheet over the list", ctx do
    {:ok, view, _html} = live(ctx.conn, ~p"/admin/events/#{ctx.event}/attendees?q=Garbo")
    refute has_element?(view, "#ticket-sheet")

    view |> element("#tickets-#{ctx.named.id}") |> render_click()

    assert has_element?(view, "#ticket-sheet #change-ticket-type-form")
    # the list stays as it was behind it
    assert has_element?(view, "#tickets-#{ctx.named.id}")
    refute has_element?(view, "#tickets-#{ctx.other.id}")
  end

  test "changing the ticket type in the sheet updates the row", ctx do
    {:ok, view, _html} =
      live(ctx.conn, ~p"/admin/events/#{ctx.event}/attendees/#{ctx.named.id}")

    view
    |> form("#change-ticket-type-form", %{ticket_type_id: ctx.vip.id})
    |> render_submit()

    assert Tiki.Orders.get_ticket!(ctx.named.id).ticket_type_id == ctx.vip.id
    assert has_element?(view, "#tickets-#{ctx.named.id}", Tiki.Localizer.localize(ctx.vip).name)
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

  test "check-in searches and filters", ctx do
    {:ok, view, _html} =
      live(ctx.conn, ~p"/admin/events/#{ctx.event}/check-in?ticket_type=#{ctx.vip.id}")

    assert has_element?(view, "#tickets-#{ctx.vip_ticket.id}")
    refute has_element?(view, "#tickets-#{ctx.named.id}")

    view
    |> form("#check-in-search", %{q: "Garbo", ticket_type: [""]})
    |> render_change()

    assert has_element?(view, "#tickets-#{ctx.named.id}")
    refute has_element?(view, "#tickets-#{ctx.vip_ticket.id}")
  end
end
