defmodule TikiWeb.AdminLive.TicketTypeFormTest do
  use TikiWeb.ConnCase

  import Phoenix.LiveViewTest

  alias TikiWeb.FormsLiveHelpers

  setup :register_and_log_in_user

  test "a new ticket type defaults to the event's start and end time", %{conn: conn, user: user} do
    event =
      Tiki.EventsFixtures.event_fixture(%{
        start_time: ~U[2026-06-01 16:00:00Z],
        end_time: ~U[2026-06-01 20:00:00Z]
      })

    conn = FormsLiveHelpers.as_team_admin(conn, user, event)
    {:ok, view, _html} = live(conn, ~p"/admin/events/#{event}/tickets/types/new")

    # Stockholm is UTC+2 in June.
    assert has_element?(
             view,
             ~s|input[name="ticket_type[start_time]"][value^="2026-06-01T18:00"]|
           )

    assert has_element?(view, ~s|input[name="ticket_type[end_time]"][value^="2026-06-01T22:00"]|)
  end
end
