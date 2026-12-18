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

  defp anonymize(event) do
    {:ok, _} = Tiki.Forms.anonymize_responses(event)
    Tiki.Events.get_event!(event.id)
  end

  test "a ticket without details is flagged until the answers are anonymised", %{
    conn: conn,
    event: event,
    ticket: ticket
  } do
    {:ok, view, _html} = live(conn, ~p"/admin/events/#{event}/attendees/#{ticket.id}")
    assert has_element?(view, "#missing-details-warning")
    refute has_element?(view, "#answers-anonymized")

    {:ok, view, _html} = live(conn, ~p"/admin/events/#{event}/attendees")
    assert has_element?(view, "#missing-details-#{ticket.id}")

    # past the date, but not anonymised yet
    event = end_event(event)

    {:ok, view, _html} = live(conn, ~p"/admin/events/#{event}/attendees/#{ticket.id}")
    assert has_element?(view, "#missing-details-warning")

    event = anonymize(event)

    {:ok, view, _html} = live(conn, ~p"/admin/events/#{event}/attendees/#{ticket.id}")
    assert has_element?(view, "#answers-anonymized")
    refute has_element?(view, "#missing-details-warning")

    {:ok, view, _html} = live(conn, ~p"/admin/events/#{event}/attendees")
    refute has_element?(view, "#missing-details-#{ticket.id}")
  end

  test "once anonymised, answers can't be filtered by", %{
    conn: conn,
    event: event,
    ticket: ticket
  } do
    {:ok, view, _html} = live(conn, ~p"/admin/events/#{event}/attendees")
    refute has_element?(view, "#answers-anonymized-note")

    event = event |> end_event() |> anonymize()

    # an old link with an answer filter still lists the attendees
    {:ok, view, _html} = live(conn, ~p"/admin/events/#{event}/attendees?answer[1][]=vegan")
    assert has_element?(view, "#answers-anonymized-note")
    assert has_element?(view, "#tickets-#{ticket.id}")
  end
end
