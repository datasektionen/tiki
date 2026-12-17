defmodule Tiki.Policy.Checks do
  alias Tiki.Accounts
  alias Tiki.Teams
  alias Tiki.Events

  @permission_service Application.compile_env(:tiki, :permission_service_module)

  def hive(%Accounts.Scope{user: user}, object, permission), do: hive(user, object, permission)

  def hive(%Accounts.User{} = user, _object, permission) do
    @permission_service.get_permissions(user)
    |> Enum.any?(fn p -> p == permission end)
  end

  # Team roles come from `Teams.roles/1`: local memberships on local teams,
  # Hive on Hive teams.

  def any_team_role(%Accounts.Scope{user: user}, object, role),
    do: any_team_role(user, object, role)

  def any_team_role(%Accounts.User{} = user, _object, role) do
    user |> Teams.roles() |> Enum.any?(&match?({_team, ^role}, &1))
  end

  def team_role(%Accounts.Scope{user: user}, object, role), do: team_role(user, object, role)

  def team_role(%Accounts.User{} = user, %Teams.Team{id: team_id}, role),
    do: has_team_role?(user, team_id, role)

  def team_role(%Accounts.User{} = user, %Events.Event{team_id: team_id}, role),
    do: has_team_role?(user, team_id, role)

  defp has_team_role?(user, team_id, role) do
    user |> Teams.roles() |> Enum.any?(&match?({%{id: ^team_id}, ^role}, &1))
  end
end
