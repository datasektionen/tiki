defmodule TikiWeb.AdminLive.TeamHiveTest do
  use TikiWeb.ConnCase

  import Phoenix.LiveViewTest
  import Tiki.AccountsFixtures
  import Tiki.TeamsFixtures

  alias Tiki.Repo
  alias Tiki.Support.PermissionServiceMock, as: Hive
  alias Tiki.Teams.Membership

  defp slug, do: "team-#{System.unique_integer([:positive])}"

  defp hive_team do
    team_fixture(%{slug: slug()})
    |> Ecto.Changeset.change(membership_source: :hive)
    |> Repo.update!()
  end

  describe "Hive team pages" do
    setup do
      team = hive_team()
      member = oidc_user_fixture()
      Hive.grant_team_role(member, team.slug, :member)

      %{team: team, member: member}
    end

    test "list Hive members, without member actions", %{conn: conn, team: team, member: member} do
      {:ok, lv, _html} =
        conn |> log_in_user(admin_user_fixture()) |> live(~p"/admin/teams/#{team}")

      assert has_element?(lv, "#members-#{member.id}")
      refute has_element?(lv, "a[href^='/admin/teams/#{team.id}/members/']")
      refute has_element?(lv, "#members [phx-click]")
    end

    test "Hive admins manage the team page, not its members", %{
      conn: conn,
      team: team,
      member: member
    } do
      admin = oidc_user_fixture()
      Hive.grant_team_role(admin, team.slug, :admin)

      {:ok, lv, _html} =
        conn
        |> log_in_user(admin)
        |> Plug.Test.init_test_session(%{current_team_id: team.id})
        |> live(~p"/admin/team/members")

      assert has_element?(lv, "#members-#{member.id}")
      assert has_element?(lv, "a[href='/admin/team/edit']")
      refute has_element?(lv, "a[href='/admin/team/members/new']")
    end

    test "say when Hive can't be reached", %{conn: conn, team: team} do
      Hive.make_unreachable(team.slug)

      {:ok, lv, _html} =
        conn |> log_in_user(admin_user_fixture()) |> live(~p"/admin/teams/#{team}")

      assert has_element?(lv, "div#members")
      refute has_element?(lv, "#members tr")
    end
  end

  describe "creating a Hive team" do
    test "site admins create it with a slug, without local members", %{conn: conn} do
      slug = slug()

      {:ok, lv, _html} =
        conn |> log_in_user(admin_user_fixture()) |> live(~p"/admin/teams/new")

      lv
      |> form("#team-form",
        team: %{
          name: "Hive team",
          contact_email: "hive@kth.se",
          membership_source: "hive",
          slug: slug
        }
      )
      |> render_submit()

      team = Repo.get_by!(Tiki.Teams.Team, slug: slug)
      assert team.membership_source == :hive
      refute Repo.get_by(Membership, team_id: team.id)
    end

    test "needs a slug", %{conn: conn} do
      {:ok, lv, _html} =
        conn |> log_in_user(admin_user_fixture()) |> live(~p"/admin/teams/new")

      lv
      |> form("#team-form",
        team: %{name: "No slug", contact_email: "hive@kth.se", membership_source: "hive"}
      )
      |> render_submit()

      refute Repo.get_by(Tiki.Teams.Team, name: "No slug")
    end
  end

  describe "changing member source on the edit page" do
    setup do
      team = team_fixture(%{slug: slug()})
      local = user_fixture()
      Repo.insert!(%Membership{user_id: local.id, team_id: team.id, role: :admin})

      hive_member = oidc_user_fixture()
      Hive.grant_team_role(hive_member, team.slug, :member)

      %{team: team, local: local, hive_member: hive_member}
    end

    test "site admins preview Hive members and switch in one save", %{
      conn: conn,
      team: team,
      hive_member: hive_member
    } do
      {:ok, lv, _html} =
        conn |> log_in_user(admin_user_fixture()) |> live(~p"/admin/teams/#{team}/edit")

      refute has_element?(lv, "#hive-preview")
      lv |> element("#preview-hive") |> render_click()
      assert has_element?(lv, "#hive-preview-#{hive_member.id}")

      lv |> form("#team-form", team: %{membership_source: "hive"}) |> render_change()
      assert has_element?(lv, "#source-warning")

      lv |> form("#team-form", team: %{membership_source: "hive"}) |> render_submit()
      assert Repo.reload!(team).membership_source == :hive
      refute Repo.get_by(Membership, team_id: team.id)
    end

    test "team admins don't see the Hive fields", %{conn: conn, team: team, local: local} do
      {:ok, lv, _html} =
        conn
        |> log_in_user(local)
        |> Plug.Test.init_test_session(%{current_team_id: team.id})
        |> live(~p"/admin/team/edit")

      refute has_element?(lv, "#hive-fields")
    end
  end
end
