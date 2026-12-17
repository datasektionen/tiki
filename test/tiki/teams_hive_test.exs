defmodule Tiki.TeamsHiveTest do
  use Tiki.DataCase, async: true

  import Tiki.AccountsFixtures
  import Tiki.TeamsFixtures

  alias Tiki.Accounts.Scope
  alias Tiki.Teams
  alias Tiki.Teams.Membership

  defp slug, do: "team-#{System.unique_integer([:positive])}"

  defp hive_team(attrs \\ %{}) do
    team_fixture(Map.put_new(attrs, :slug, slug()))
    |> Ecto.Changeset.change(membership_source: :hive)
    |> Repo.update!()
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
end
