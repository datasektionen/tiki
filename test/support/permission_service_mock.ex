defmodule Tiki.Support.PermissionServiceMock do
  @moduledoc """
  Mock implementation of PermissionService for testing.

  This mock allows tests to control user permissions without relying on
  an external Hive API. By default, users have no permissions, but tests
  can grant permissions using `grant_permission/2`.
  """

  use GenServer
  @behaviour PermissionService

  alias Tiki.Accounts.User

  ## Public API

  @impl PermissionService
  def start_link(opts) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  @impl PermissionService
  def get_permissions(%User{} = user) do
    GenServer.call(__MODULE__, {:get_permissions, user})
  end

  @impl PermissionService
  def get_team_roles(%User{} = user) do
    GenServer.call(__MODULE__, {:get_team_roles, user})
  end

  @impl PermissionService
  def list_team_members(slug) do
    GenServer.call(__MODULE__, {:list_team_members, slug})
  end

  @impl PermissionService
  def evict(_user), do: :ok

  @doc """
  Gives a user a Hive team role by team slug (`"*"` for every Hive team), and
  lists them as a member of that team.
  """
  def grant_team_role(%User{} = user, slug, role) when role in [:admin, :member] do
    GenServer.call(__MODULE__, {:grant_team_role, user, slug, role})
  end

  @doc "Makes listing a team's members fail, as when Hive is down."
  def make_unreachable(slug) do
    GenServer.call(__MODULE__, {:make_unreachable, slug})
  end

  @impl PermissionService
  def clear do
    GenServer.cast(__MODULE__, :clear)
    :ok
  end

  @doc """
  Grants a permission to a user for testing purposes.

  ## Examples

      iex> grant_permission(user, "admin")
      :ok
  """
  def grant_permission(%User{id: user_id}, permission) when is_binary(permission) do
    GenServer.call(__MODULE__, {:grant_permission, user_id, permission})
  end

  @doc """
  Revokes a permission from a user for testing purposes.

  ## Examples

      iex> revoke_permission(user, "admin")
      :ok
  """
  def revoke_permission(%User{id: user_id}, permission) when is_binary(permission) do
    GenServer.call(__MODULE__, {:revoke_permission, user_id, permission})
  end

  ## GenServer Callbacks

  @impl GenServer
  def init(_opts) do
    {:ok, initial_state()}
  end

  @impl GenServer
  def handle_call({:get_permissions, %User{id: user_id}}, _from, state) do
    permissions = Map.get(state.permissions, user_id, [])
    {:reply, permissions, state}
  end

  # team_roles: %{{user_id, slug} => {kth_id, role}}
  def handle_call({:get_team_roles, %User{id: user_id}}, _from, state) do
    roles = for {{^user_id, slug}, {_kth_id, role}} <- state.team_roles, do: {slug, role}
    {:reply, roles, state}
  end

  def handle_call({:list_team_members, slug}, _from, state) do
    members =
      for {{_user_id, ^slug}, {kth_id, role}} <- state.team_roles,
          do: %{username: kth_id, role: role}

    reply = if slug in state.unreachable, do: {:error, :unreachable}, else: {:ok, members}
    {:reply, reply, state}
  end

  def handle_call({:make_unreachable, slug}, _from, state) do
    {:reply, :ok, update_in(state.unreachable, &[slug | &1])}
  end

  def handle_call({:grant_team_role, user, slug, role}, _from, state) do
    {:reply, :ok, put_in(state, [:team_roles, {user.id, slug}], {user.kth_id, role})}
  end

  def handle_call({:grant_permission, user_id, permission}, _from, state) do
    current_permissions = Map.get(state.permissions, user_id, [])
    new_permissions = Enum.uniq([permission | current_permissions])
    new_state = put_in(state.permissions[user_id], new_permissions)
    {:reply, :ok, new_state}
  end

  def handle_call({:revoke_permission, user_id, permission}, _from, state) do
    current_permissions = Map.get(state.permissions, user_id, [])
    new_permissions = List.delete(current_permissions, permission)
    new_state = put_in(state.permissions[user_id], new_permissions)
    {:reply, :ok, new_state}
  end

  @impl GenServer
  def handle_cast(:clear, _state) do
    {:noreply, initial_state()}
  end

  defp initial_state do
    %{permissions: %{}, team_roles: %{}, unreachable: []}
  end
end
