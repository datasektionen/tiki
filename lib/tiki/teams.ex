defmodule Tiki.Teams do
  @moduledoc """
  The Teams context.
  """

  import Ecto.Query, warn: false
  alias Tiki.Teams.Membership
  alias Ecto.Multi
  alias Tiki.Repo

  alias Tiki.Accounts.User
  alias Tiki.Teams.Team

  @permission_service Application.compile_env(:tiki, :permission_service_module)

  @doc """
  Returns the list of teams.

  ## Examples

      iex> list_teams()
      [%Team{}, ...]

  """
  def list_teams do
    Repo.all(from t in Team, order_by: [asc: t.name])
  end

  @doc """
  Gets a single team.

  Raises `Ecto.NoResultsError` if the Team does not exist.

  ## Examples

      iex> get_team!(123)
      %Team{}

      iex> get_team!(456)
      ** (Ecto.NoResultsError)

  """
  def get_team!(id), do: Repo.get!(Team, id)

  @doc """
  Gets statistics for an event. Returns a map with stats. Current statistics:

  * `:total_sales`, total sales in SEK
  * `:tickets_sold` total tickets sold
  """
  def get_team_stats!(id) do
    orders =
      Tiki.Orders.order_stats_query()
      |> join(:inner, [o], e in assoc(o, :event))
      |> where([..., e], e.team_id == ^id)

    query =
      from o in subquery(orders),
        select: %{
          total_sales: coalesce(sum(o.order_price), 0),
          tickets_sold: coalesce(sum(o.ticket_count), 0),
          total_events:
            subquery(from e in Tiki.Events.Event, where: e.team_id == ^id, select: count(e.id))
        }

    old_orders = where(orders, [o], o.inserted_at <= fragment("now() - interval '1 month'"))

    last_month_query =
      from o in subquery(old_orders),
        select: %{
          total_sales: coalesce(sum(o.order_price), 0),
          tickets_sold: coalesce(sum(o.ticket_count), 0),
          total_events:
            subquery(
              from e in Tiki.Events.Event,
                where:
                  e.team_id == ^id and e.inserted_at >= fragment("now() - interval '1 month'"),
                select: count(e.id)
            )
        }

    last_month = Repo.one!(last_month_query)
    current = Repo.one!(query)

    Map.put(current, :last_month, last_month)
  end

  @doc """
  Gets a single team. Returns either team or nil if not found.

  ## Examples

      iex> get_team(123)
      %Team{}

      iex> get_team(456)
      nil

  """
  def get_team(id), do: Repo.get(Team, id)

  @doc """
  Creates a team.

  ## Examples

      iex> create_team(%{field: value})
      {:ok, %Team{}}

      iex> create_team(%{field: bad_value})
      {:error, %Ecto.Changeset{}}

  """
  def create_team(attrs \\ %{}, opts \\ []) do
    team = Team.admin_changeset(%Team{}, attrs)

    # A Hive team's members come only from Hive.
    member_ids =
      if Ecto.Changeset.get_field(team, :membership_source) == :hive,
        do: [],
        else: Keyword.get(opts, :members, [])

    multi = Multi.insert(Multi.new(), :team, team)

    result =
      Enum.reduce(member_ids, multi, fn id, multi ->
        Multi.insert(multi, "membership_#{id}", fn %{team: team} ->
          %Membership{team_id: team.id}
          |> Membership.changeset(%{user_id: id, role: :admin})
        end)
      end)
      |> Repo.transaction()

    case result do
      {:ok, %{team: team}} ->
        {:ok, team}

      {:error, :team, changeset, _} ->
        {:error, changeset}

      {:error, membership_id, changeset, _} when is_binary(membership_id) ->
        {:error, changeset}
    end
  end

  @doc """
  Updates a team.

  ## Examples

      iex> update_team(scope, team, %{field: new_value})
      {:ok, %Team{}}

      iex> update_team(scope, team, %{field: bad_value})
      {:error, %Ecto.Changeset{}}

      iex> update_team(unauthorized_scope, team, attrs)
      {:error, :unauthorized}

  """
  def update_team(%Tiki.Accounts.Scope{} = scope, %Team{} = team, attrs) do
    with :ok <- Tiki.Policy.authorize(:team_update, scope.user, team) do
      # Only site admins may set the slug and member source: they decide who gets access.
      if Tiki.Policy.authorize?(:team_admin, scope.user, team),
        do: admin_update_team(team, attrs),
        else: Repo.update(Team.changeset(team, attrs))
    end
  end

  # Changing where members come from deletes the local memberships: a `:hive`
  # team's members come only from Hive, and a team moved back to `:local`
  # starts with none.
  defp admin_update_team(team, attrs) do
    changeset = Team.admin_changeset(team, attrs)

    Repo.transaction(fn ->
      if Ecto.Changeset.changed?(changeset, :membership_source),
        do: Repo.delete_all(from m in Membership, where: m.team_id == ^team.id)

      case Repo.update(changeset) do
        {:ok, team} -> team
        {:error, changeset} -> Repo.rollback(changeset)
      end
    end)
  end

  @doc """
  Deletes a team.

  ## Examples

      iex> delete_team(scope, team)
      {:ok, %Team{}}

      iex> delete_team(unauthorized_scope, team)
      {:error, :unauthorized}

  """
  def delete_team(%Tiki.Accounts.Scope{} = scope, %Team{} = team) do
    with :ok <- Tiki.Policy.authorize(:team_admin, scope.user, team) do
      Repo.delete(team)
    end
  end

  @doc """
  Returns an `%Ecto.Changeset{}` for tracking team changes.

  ## Examples

      iex> change_team(team)
      %Ecto.Changeset{data: %Team{}}

  """
  def change_team(%Team{} = team, attrs \\ %{}) do
    Team.admin_changeset(team, attrs)
  end

  alias Tiki.Teams.Membership

  @doc """
  Returns the list of team_membership.

  ## Examples

      iex> list_team_membership()
      [%Membership{}, ...]

  """
  def list_team_membership do
    Repo.all(Membership)
  end

  @doc """
  Gets a single membership. Also preloads the user and team
  for the membership.

  Raises `Ecto.NoResultsError` if the Membership does not exist.

  ## Examples

      iex> get_membership!(123)
      %Membership{}

      iex> get_membership!(456)
      ** (Ecto.NoResultsError)

  """
  def get_membership!(id) do
    query =
      from m in Membership,
        where: m.id == ^id,
        join: u in assoc(m, :user),
        join: t in assoc(m, :team),
        preload: [user: u, team: t]

    Repo.one!(query)
  end

  @doc """
  Creates a membership with authorization.

  ## Examples

      iex> create_membership(scope, team_id, %{user_id: 123, role: :member})
      {:ok, %Membership{}}

      iex> create_membership(scope, team_id, %{user_id: 123})
      {:error, %Changeset{}}


      iex> create_membership(unauthorized_scope, team_id, attrs)
      {:error, :unauthorized}

  """
  def create_membership(%Tiki.Accounts.Scope{} = scope, team_id, attrs \\ %{})
      when is_integer(team_id) do
    team = get_team!(team_id)

    with :ok <- Tiki.Policy.authorize(:team_update, scope.user, team) do
      %Membership{team_id: team_id}
      |> Membership.changeset(attrs)
      |> Repo.insert()
    end
  end

  @doc """
  Updates a membership.
  ## Examples

      iex> update_membership(scope, membership, %{role: :admin})
      {:ok, %Membership{}}

      iex> update_membership(unauthorized_scope, membership, attrs)
      {:error, :unauthorized}

  """
  def update_membership(%Tiki.Accounts.Scope{} = scope, %Membership{} = membership, attrs) do
    team = get_team!(membership.team_id)

    with :ok <- Tiki.Policy.authorize(:team_update, scope.user, team) do
      membership
      |> Membership.changeset(attrs)
      |> Repo.update()
    end
  end

  @doc """
  Deletes a membership, authorized against the membership's own team.

  ## Examples

      iex> delete_membership(scope, membership)
      {:ok, %Membership{}}

      iex> delete_membership(unauthorized_scope, membership)
      {:error, :unauthorized}

  """
  def delete_membership(%Tiki.Accounts.Scope{} = scope, %Membership{} = membership) do
    team = get_team!(membership.team_id)

    with :ok <- Tiki.Policy.authorize(:team_update, scope.user, team) do
      Repo.delete(membership)
    end
  end

  @doc """
  Returns an `%Ecto.Changeset{}` for tracking membership changes.

  ## Examples

      iex> change_membership(membership)
      %Ecto.Changeset{data: %Membership{}}

  """
  def change_membership(%Membership{} = membership, attrs \\ %{}) do
    Membership.changeset(membership, attrs)
  end

  @doc """
  Returns the user's roles in teams as `{team, role}`, sorted by team name:
  local memberships on `:local` teams, and Hive roles on `:hive` teams. An
  admin is also a member, so each team appears once, with the highest role.

  Uses `user.team_roles` when loaded (`load_roles/1`), and the user's
  memberships when preloaded (the session lookup preloads them).
  """
  def roles(%User{team_roles: roles}) when is_list(roles), do: roles
  def roles(%User{} = user), do: lookup_roles(user)

  defp lookup_roles(user) do
    %{memberships: memberships} = Repo.preload(user, memberships: :team)

    local =
      for %{team: %Team{membership_source: :local} = team, role: role} <- memberships,
          do: {team, role}

    # `:admin` sorts before `:member`, so uniq_by keeps a team's highest role.
    (local ++ hive_roles(user))
    |> Enum.sort_by(fn {team, role} -> {String.downcase(team.name), role} end)
    |> Enum.uniq_by(fn {team, _role} -> team.id end)
  end

  # Slugs only count for `:hive` teams; "*" means every Hive team.
  defp hive_roles(user), do: user |> @permission_service.get_team_roles() |> hive_teams()

  defp hive_teams([]), do: []

  defp hive_teams(roles) do
    slugs = for {slug, _role} <- roles, do: slug
    query = where(Team, membership_source: :hive)

    teams =
      if("*" in slugs,
        do: query,
        else: where(query, [t], t.slug in ^slugs)
      )
      |> Repo.all()

    for team <- teams,
        {slug, role} <- roles,
        slug in [team.slug, "*"],
        do: {team, role}
  end

  @doc """
  Puts the user's team roles in `user.team_roles`, so that policy checks during
  the request don't look them up again. Done on admin pages only.
  """
  def load_roles(%User{} = user), do: %{user | team_roles: lookup_roles(user)}

  @doc """
  Drops cached Hive data for the user, so the next lookup asks Hive. Called on
  login, so a change in Hive shows after logging in again.
  """
  def refresh_hive(%User{} = user), do: @permission_service.evict(user)

  @doc """
  Lists a team's members, from its source, as `%{user, kth_id, role,
  membership}`: `user` is nil for Hive members without a Tiki account,
  `membership` is nil for Hive members. Admins first, then by name.
  """
  def list_members(%Team{membership_source: :hive} = team), do: list_hive_members(team)

  def list_members(%Team{} = team) do
    members =
      for m <- get_members_for_team(team.id),
          do: %{user: m.user, kth_id: m.user.kth_id, role: m.role, membership: m}

    {:ok, sort_members(members)}
  end

  @doc """
  Lists who Hive gives access to for the team's slug, in the shape of
  `list_members/1`. For a `:local` team this is a preview of switching it to
  Hive.
  """
  def list_hive_members(%Team{slug: nil}), do: {:ok, []}

  def list_hive_members(%Team{slug: slug}) do
    with {:ok, members} <- @permission_service.list_team_members(slug) do
      kth_ids = Enum.map(members, & &1.username)
      users = Repo.all(from u in User, where: u.kth_id in ^kth_ids) |> Map.new(&{&1.kth_id, &1})

      members =
        for m <- members,
            do: %{user: users[m.username], kth_id: m.username, role: m.role, membership: nil}

      {:ok, sort_members(members)}
    end
  end

  defp sort_members(members) do
    # `:admin` sorts before `:member`.
    Enum.sort_by(members, &{&1.role, (&1.user && &1.user.full_name) || &1.kth_id})
  end

  @doc """
  Preloads all the teams that a user is member of, given a user or
  a list of users.

  ## Examples

      iex> preload_teams(users)
      [%User{memberships: [%Membership{team: %Team{}}, ...]}, ...]

      iex> preload_teams(user)
      %User{memberships: [%Membership{team: %Team{}}, ...]}
  """
  def preload_teams(users) do
    query =
      from m in Membership,
        join: team in assoc(m, :team),
        preload: [team: team]

    Repo.preload(users, memberships: query)
  end

  @doc """
  Returns the current memebrships of a team.

  ## Examples

      iex> get_members_for_team(123)
      [%Membership{user: %User{}}, ...]
  """
  def get_members_for_team(team_id) do
    query =
      from m in Membership,
        join: u in assoc(m, :user),
        where: m.team_id == ^team_id,
        preload: [user: u]

    Repo.all(query)
  end
end
