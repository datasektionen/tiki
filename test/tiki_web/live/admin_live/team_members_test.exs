defmodule TikiWeb.AdminLive.TeamMembersTest do
  use TikiWeb.ConnCase

  import Phoenix.LiveViewTest

  alias Tiki.Teams.Membership

  setup :register_and_log_in_user

  setup %{conn: conn, user: user} do
    team = Tiki.TeamsFixtures.team_fixture()
    Tiki.Repo.insert!(%Membership{user_id: user.id, team_id: team.id, role: :admin})

    %{conn: Plug.Test.init_test_session(conn, %{current_team_id: team.id}), team: team}
  end

  test "team admins delete members of their team", %{conn: conn, team: team} do
    other = Tiki.AccountsFixtures.user_fixture()

    membership =
      Tiki.Repo.insert!(%Membership{user_id: other.id, team_id: team.id, role: :member})

    {:ok, lv, _html} = live(conn, ~p"/admin/team/members")
    render_click(lv, "delete", %{id: membership.id})

    refute Tiki.Repo.get(Membership, membership.id)
  end

  test "team admins can't delete members of another team", %{conn: conn} do
    other_membership = Tiki.TeamsFixtures.membership_fixture()

    {:ok, lv, _html} = live(conn, ~p"/admin/team/members")
    render_click(lv, "delete", %{id: other_membership.id})

    assert Tiki.Repo.get(Membership, other_membership.id)
  end
end
