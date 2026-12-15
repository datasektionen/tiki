defmodule TikiWeb.AdminLive.EventDeleteTest do
  use TikiWeb.ConnCase

  import Phoenix.LiveViewTest

  alias TikiWeb.FormsLiveHelpers

  setup :register_and_log_in_user

  test "shows an error instead of crashing when the event has orders", %{conn: conn, user: user} do
    event = Tiki.EventsFixtures.event_fixture()
    Tiki.OrdersFixtures.order_fixture(%{}, event: event)
    conn = FormsLiveHelpers.as_team_admin(conn, user, event)

    {:ok, view, _html} = live(conn, ~p"/admin/events/#{event}/delete")

    html =
      view
      |> form("#delete-dialog form", %{"confirm" => event.name})
      |> render_submit()

    assert html =~ "has orders"
    assert Tiki.Repo.get(Tiki.Events.Event, event.id)
  end
end
