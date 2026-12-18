defmodule TikiWeb.AdminLive.EventScopingTest do
  use TikiWeb.ConnCase

  import Phoenix.LiveViewTest
  import Tiki.OrdersFixtures

  alias TikiWeb.FormsLiveHelpers

  setup :register_and_log_in_user

  test "the order page only shows orders of the event", %{conn: conn, user: user} do
    order = order_fixture()
    other_order = order_fixture()
    conn = FormsLiveHelpers.as_team_admin(conn, user, order.event)

    assert {:ok, _view, _html} = live(conn, ~p"/admin/events/#{order.event}/orders/#{order}")

    assert_raise Ecto.NoResultsError, fn ->
      live(conn, ~p"/admin/events/#{order.event}/orders/#{other_order}")
    end
  end
end
