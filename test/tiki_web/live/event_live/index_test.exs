defmodule TikiWeb.EventLive.IndexTest do
  use TikiWeb.ConnCase

  import Phoenix.LiveViewTest
  import Tiki.EventsFixtures

  defp in_days(days), do: DateTime.add(DateTime.utc_now(), days, :day)

  # the event ids in the order the page links to them
  defp event_ids(html) do
    Regex.scan(~r|href="/events/([0-9a-f-]{36})"|, html, capture: :all_but_first)
    |> List.flatten()
  end

  test "lists upcoming or past events, by date or popularity", %{conn: conn} do
    upcoming = event_fixture(%{start_time: in_days(7)})
    recent = event_fixture(%{start_time: in_days(-7)})
    popular = event_fixture(%{start_time: in_days(-14)})
    Tiki.OrdersFixtures.order_fixture(%{status: :paid}, event: popular)

    {:ok, lv, html} = live(conn, ~p"/events")
    assert event_ids(html) == [upcoming.id]

    # past events, newest first
    html = lv |> element(~s|#date-dropdown [phx-click*="past"]|) |> render_click()
    assert event_ids(html) == [recent.id, popular.id]

    html = lv |> element(~s|#sort-by [phx-click*="-popularity"]|) |> render_click()
    assert event_ids(html) == [popular.id, recent.id]
  end
end
