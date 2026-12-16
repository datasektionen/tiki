defmodule TikiWeb.AdminLive.MembershipFormTest do
  use TikiWeb.ConnCase

  import Phoenix.LiveViewTest

  setup :register_and_log_in_user

  test "team admins find users to add by email", %{conn: conn, user: user} do
    team = Tiki.TeamsFixtures.team_fixture()
    Tiki.Repo.insert!(%Tiki.Teams.Membership{user_id: user.id, team_id: team.id, role: :admin})
    other = Tiki.AccountsFixtures.user_fixture()

    conn = Plug.Test.init_test_session(conn, %{current_team_id: team.id})
    {:ok, lv, _html} = live(conn, ~p"/admin/team/members/new")

    lv
    |> element("#user-select-component-combobox input[name=q]")
    |> render_change(%{q: other.email})

    assert has_element?(lv, ~s|#user-select-component-options [data-id="#{other.id}"]|)
  end
end
