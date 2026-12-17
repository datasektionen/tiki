defmodule Tiki.TeamsHiveTest do
  use Tiki.DataCase, async: true

  import Tiki.AccountsFixtures
  import Tiki.TeamsFixtures

  alias Tiki.Accounts.Scope
  alias Tiki.Support.PermissionServiceMock, as: Hive
  alias Tiki.Teams
  alias Tiki.Teams.Membership

  defp slug, do: "team-#{System.unique_integer([:positive])}"

  defp hive_team(attrs \\ %{}) do
    team_fixture(Map.put_new(attrs, :slug, slug()))
    |> Ecto.Changeset.change(membership_source: :hive)
    |> Repo.update!()
  end

  defp role_ids(user) do
    user |> Teams.roles() |> Enum.map(fn {team, role} -> {team.id, role} end) |> Enum.sort()
  end

  describe "roles/1" do
    test "gives Hive roles on Hive teams by slug" do
      member_of = hive_team()
      admin_of = hive_team()
      user = oidc_user_fixture()

      Hive.grant_team_role(user, member_of.slug, :member)
      Hive.grant_team_role(user, admin_of.slug, :admin)

      assert role_ids(user) == Enum.sort([{member_of.id, :member}, {admin_of.id, :admin}])
    end

    test "ignores Hive roles for a local team with that slug" do
      team = team_fixture(%{slug: slug()})
      user = oidc_user_fixture()

      Hive.grant_team_role(user, team.slug, :admin)

      assert role_ids(user) == []
    end

    test "ignores local memberships on a Hive team" do
      team = hive_team()
      user = oidc_user_fixture()
      Repo.insert!(%Membership{team_id: team.id, user_id: user.id, role: :admin})

      assert role_ids(user) == []
    end

    test "\"*\" gives the role on every Hive team" do
      a = hive_team()
      b = hive_team()
      user = oidc_user_fixture()

      Hive.grant_team_role(user, "*", :admin)

      roles = role_ids(user)
      assert {a.id, :admin} in roles
      assert {b.id, :admin} in roles
    end
  end

  describe "policy on Hive teams" do
    test "a Hive admin may update the team, a Hive member only read it" do
      team = hive_team()
      admin = oidc_user_fixture()
      member = oidc_user_fixture()
      Hive.grant_team_role(admin, team.slug, :admin)
      Hive.grant_team_role(member, team.slug, :member)

      assert Tiki.Policy.authorize?(:team_update, admin, team)
      refute Tiki.Policy.authorize?(:team_update, member, team)
      assert Tiki.Policy.authorize?(:team_read, member, team)
      refute Tiki.Policy.authorize?(:team_read, oidc_user_fixture(), team)
    end

    test "uses roles loaded on the user" do
      team = hive_team()
      user = oidc_user_fixture() |> Teams.load_roles()

      # Granted after loading: not seen until roles are loaded again.
      Hive.grant_team_role(user, team.slug, :member)

      refute Tiki.Policy.authorize?(:team_read, user, team)
      assert Tiki.Policy.authorize?(:team_read, Teams.load_roles(user), team)
    end
  end

  describe "changing the member source" do
    test "to Hive deletes local memberships" do
      team = team_fixture(%{slug: slug()})
      user = user_fixture()
      Repo.insert!(%Membership{team_id: team.id, user_id: user.id, role: :admin})
      scope = Scope.for(user: admin_user_fixture().id)

      assert {:ok, team} = Teams.update_team(scope, team, %{membership_source: "hive"})
      assert team.membership_source == :hive
      assert Teams.get_members_for_team(team.id) == []
    end

    test "keeps memberships when the source is unchanged" do
      team = team_fixture(%{slug: slug()})
      user = user_fixture()
      Repo.insert!(%Membership{team_id: team.id, user_id: user.id, role: :admin})
      scope = Scope.for(user: admin_user_fixture().id)

      assert {:ok, _team} = Teams.update_team(scope, team, %{name: "Renamed"})
      assert [_] = Teams.get_members_for_team(team.id)
    end

    test "to Hive needs a slug" do
      team = team_fixture()
      user = user_fixture()
      Repo.insert!(%Membership{team_id: team.id, user_id: user.id, role: :admin})
      scope = Scope.for(user: admin_user_fixture().id)

      assert {:error, %Ecto.Changeset{errors: [slug: _]}} =
               Teams.update_team(scope, team, %{membership_source: "hive"})

      assert Teams.get_team!(team.id).membership_source == :local
      assert [_] = Teams.get_members_for_team(team.id)
    end

    test "is for site admins only" do
      team = team_fixture(%{slug: slug()})
      user = user_fixture()
      Repo.insert!(%Membership{team_id: team.id, user_id: user.id, role: :admin})

      assert {:ok, team} =
               Teams.update_team(Scope.for(user: user.id), team, %{membership_source: "hive"})

      assert team.membership_source == :local
    end
  end

  describe "slug" do
    test "cannot be removed from a Hive team" do
      team = hive_team()
      scope = Scope.for(user: admin_user_fixture().id)

      assert {:error, %Ecto.Changeset{errors: [slug: _]}} =
               Teams.update_team(scope, team, %{slug: ""})
    end

    test "team admins cannot change it" do
      team = team_fixture(%{slug: slug()})
      user = user_fixture()
      Repo.insert!(%Membership{team_id: team.id, user_id: user.id, role: :admin})

      assert {:ok, updated} =
               Teams.update_team(Scope.for(user: user.id), team, %{slug: "other-team"})

      assert updated.slug == team.slug
    end
  end

  describe "list_hive_members/1" do
    test "matches Hive usernames to Tiki users, admins first" do
      team = hive_team()
      member = oidc_user_fixture()
      admin = oidc_user_fixture()
      Hive.grant_team_role(member, team.slug, :member)
      Hive.grant_team_role(admin, team.slug, :admin)

      assert {:ok, members} = Teams.list_hive_members(team)

      assert Enum.map(members, &{&1.kth_id, &1.user.id, &1.role}) == [
               {admin.kth_id, admin.id, :admin},
               {member.kth_id, member.id, :member}
             ]
    end
  end
end
