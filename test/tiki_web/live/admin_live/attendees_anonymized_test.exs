defmodule TikiWeb.AdminLive.AttendeesAnonymizedTest do
  use TikiWeb.ConnCase

  import Phoenix.LiveViewTest
  import Tiki.FormsFixtures

  alias TikiWeb.FormsLiveHelpers

  setup :register_and_log_in_user

  setup %{conn: conn, user: user} do
    {order, _form} = paid_order_fixture([], 1)
    [ticket] = order.tickets
    event = Tiki.Events.get_event!(order.event_id)

    # The attendee page shows the payment method, and only knows free orders
    # without a Stripe or Swish checkout.
    order |> Ecto.Changeset.change(price: 0) |> Tiki.Repo.update!()

    %{event: event, ticket: ticket, conn: FormsLiveHelpers.as_team_admin(conn, user, event)}
  end

  defp end_event(event) do
    event
    |> Ecto.Changeset.change(start_time: ~U[2024-01-01 18:00:00Z], end_time: nil)
    |> Tiki.Repo.update!()
  end

  test "a ticket without details is flagged until the answers are anonymised", %{
    conn: conn,
    event: event,
    ticket: ticket
  } do
    {:ok, view, _html} = live(conn, ~p"/admin/events/#{event}/attendees/#{ticket.id}")
    assert render(view) =~ "Attendee has not filled in the required ticket information"

    {:ok, view, _html} = live(conn, ~p"/admin/events/#{event}/attendees")
    assert render(view) =~ "Has not filled in ticket information"

    event = end_event(event)

    {:ok, view, _html} = live(conn, ~p"/admin/events/#{event}/attendees/#{ticket.id}")
    html = render(view)
    assert html =~ "Answers anonymised on"
    refute html =~ "Attendee has not filled in the required ticket information"

    {:ok, view, _html} = live(conn, ~p"/admin/events/#{event}/attendees")
    refute render(view) =~ "Has not filled in ticket information"
  end
end
