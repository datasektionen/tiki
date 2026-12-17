defmodule PermissionService do
  @moduledoc """
  Behaviour for permission services.

  This behaviour defines the contract for services that manage user permissions.
  Implementations can be external APIs (like Hive) or test mocks.
  """

  alias Tiki.Accounts.User

  @typedoc "A team slug, or `\"*\"` for every Hive-managed team."
  @type slug :: String.t()

  @type team_role :: {slug(), :admin | :member}

  @doc """
  Starts the permission service GenServer.

  This is called when the service is added to the supervision tree.
  """
  @callback start_link(keyword()) :: GenServer.on_start()

  @doc """
  Gets the user's site-wide (unscoped) permissions, e.g. `["admin", "audit"]`.
  """
  @callback get_permissions(User.t()) :: [String.t()]

  @doc """
  Gets the user's team roles from Hive, by team slug: `:member` from the
  `#tiki:team-member:<slug>` tag, `:admin` from the `$tiki:team-admin:<slug>`
  permission.
  """
  @callback get_team_roles(User.t()) :: [team_role()]

  @doc """
  Lists the members of the Hive groups tagged `#tiki:team-member:<slug>`, by
  username (KTH ID), with their role in the team.
  """
  @callback list_team_members(slug()) ::
              {:ok, [%{username: String.t(), role: :admin | :member}]} | {:error, term()}

  @doc """
  Drops the cached data for one user, on every node, so the next lookup asks
  Hive again. Called on login.
  """
  @callback evict(User.t()) :: :ok

  @doc """
  Clears the permission cache.

  This is useful for invalidating cached permissions when they change.
  """
  @callback clear() :: :ok
end
