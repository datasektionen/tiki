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

  describe "team page (/admin/teams/:id)" do
    setup %{conn: conn} do
      team = Tiki.TeamsFixtures.team_fixture()
      member = Tiki.AccountsFixtures.user_fixture()
      Tiki.Repo.insert!(%Membership{user_id: member.id, team_id: team.id, role: :member})

      %{conn: conn, team: team, member: member}
    end

    test "auditors see the members, without edit actions", %{
      conn: conn,
      team: team,
      member: member
    } do
      auditor =
        Tiki.AccountsFixtures.user_fixture() |> Tiki.AccountsFixtures.grant_permission("audit")

      {:ok, lv, _html} = conn |> log_in_user(auditor) |> live(~p"/admin/teams/#{team}")

      assert render(element(lv, "#members")) =~ member.email

      refute has_element?(lv, "a[href='/admin/teams/#{team.id}/members/new?return_to=show']")
      refute has_element?(lv, "#members [phx-click]")
    end

    test "site admins see the edit actions", %{conn: conn, team: team} do
      admin = Tiki.AccountsFixtures.admin_user_fixture()

      {:ok, lv, _html} = conn |> log_in_user(admin) |> live(~p"/admin/teams/#{team}")

      assert has_element?(lv, "a[href='/admin/teams/#{team.id}/members/new?return_to=show']")
    end

    test "admins of another team are refused", %{conn: conn, team: team} do
      assert {:error, {:redirect, _}} = live(conn, ~p"/admin/teams/#{team}")
    end
  end

  describe "all teams (/admin/teams)" do
    test "auditors see no create, edit or delete actions", %{conn: conn} do
      auditor =
        Tiki.AccountsFixtures.user_fixture() |> Tiki.AccountsFixtures.grant_permission("audit")

      {:ok, lv, _html} = conn |> log_in_user(auditor) |> live(~p"/admin/teams")

      refute has_element?(lv, "a[href='/admin/teams/new']")
      refute has_element?(lv, "#teams [phx-click*=delete]")
    end

    test "auditors are sent back to all teams from the new team page", %{conn: conn} do
      auditor =
        Tiki.AccountsFixtures.user_fixture() |> Tiki.AccountsFixtures.grant_permission("audit")

      assert {:error, {:redirect, %{to: "/admin/teams"}}} =
               conn |> log_in_user(auditor) |> live(~p"/admin/teams/new")
    end

    test "site admins create teams without a selected team", %{conn: conn} do
      admin = Tiki.AccountsFixtures.admin_user_fixture()

      conn =
        conn |> log_in_user(admin) |> Plug.Test.init_test_session(%{current_team_id: nil})

      assert {:ok, _lv, _html} = live(conn, ~p"/admin/teams/new")
    end
  end
end
