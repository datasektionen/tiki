defmodule TikiWeb.AdminLive.EventsIndexTest do
  use TikiWeb.ConnCase

  import Phoenix.LiveViewTest
  import Tiki.EventsFixtures

  alias TikiWeb.FormsLiveHelpers

  describe "events list" do
    setup :register_and_log_in_user

    setup %{conn: conn, user: user} do
      gasque = event_fixture(%{name: "Spring Gasque"})
      pub = event_fixture(%{name: "Pub", team_id: gasque.team_id})
      other_team = event_fixture(%{name: "Other Gasque"})

      %{
        gasque: gasque,
        pub: pub,
        other_team: other_team,
        conn: FormsLiveHelpers.as_team_admin(conn, user, gasque)
      }
    end

    test "lists the team's events", ctx do
      {:ok, lv, _html} = live(ctx.conn, ~p"/admin/events")

      assert has_element?(lv, "#events-#{ctx.gasque.id}")
      assert has_element?(lv, "#events-#{ctx.pub.id}")
      refute has_element?(lv, "#events-#{ctx.other_team.id}")
    end

    test "searches by name", ctx do
      {:ok, lv, _html} = live(ctx.conn, ~p"/admin/events")

      lv |> form("#event-search", %{q: "gasq"}) |> render_change()

      assert has_element?(lv, "#events-#{ctx.gasque.id}")
      refute has_element?(lv, "#events-#{ctx.pub.id}")
    end
  end

  describe "report event picker" do
    setup %{conn: conn} do
      admin = Tiki.AccountsFixtures.admin_user_fixture()
      event = event_fixture(%{name: "Spring Gasque"})
      # the admin works in another team than the event's
      other = event_fixture()

      conn =
        conn
        |> log_in_user(admin)
        |> Plug.Test.init_test_session(%{current_team_id: other.team_id})

      %{conn: conn, event: event}
    end

    test "searches all events", ctx do
      {:ok, lv, _html} = live(ctx.conn, ~p"/admin/reports")

      lv
      |> element("#event-search-component-combobox input[name=q]")
      |> render_change(%{q: "gasq"})

      assert has_element?(lv, ~s|#event-search-component-options [data-id="#{ctx.event.id}"]|)
    end
  end
end
