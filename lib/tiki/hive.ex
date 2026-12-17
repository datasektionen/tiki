defmodule Tiki.Hive do
  @moduledoc """
  Implementation of PermissionService backed by the Hive API.

  Per user, Hive gives:

    * site-wide permissions (`admin`, `audit`) and the scoped `team-admin`
      permission from `GET /user/{kth_id}/permissions`;
    * team memberships from the groups tagged `#tiki:team-member:<slug>`, via
      `GET /tagged/team-member/memberships/{kth_id}`.

  Hive resolves subgroups and membership dates itself. Both are cached per user
  in ETS for 15 minutes. When Hive cannot be reached the last known value is
  kept and Hive is asked again with exponential backoff (5 seconds, doubling, at
  most 15). Logging in marks the user's entry as expired on every node (it is
  kept as the fallback until Hive answers).

  Team member lists are not cached.
  """

  use GenServer
  require Logger
  @behaviour PermissionService

  alias Tiki.Accounts.User

  @table :tiki_hive
  @ttl :timer.minutes(15)
  @retry_base :timer.seconds(5)
  @topic "hive:cache"
  @empty %{permissions: [], team_roles: []}

  @impl PermissionService
  def start_link(args) do
    GenServer.start_link(__MODULE__, args, name: __MODULE__)
  end

  @impl PermissionService
  def get_permissions(user), do: lookup(user).permissions

  @impl PermissionService
  def get_team_roles(user), do: lookup(user).team_roles

  @impl PermissionService
  def evict(%User{kth_id: kth_id}) when is_binary(kth_id) do
    Phoenix.PubSub.broadcast(Tiki.PubSub, @topic, {:evict, kth_id})
  end

  def evict(_user), do: :ok

  @impl PermissionService
  def clear do
    Phoenix.PubSub.broadcast(Tiki.PubSub, @topic, :clear)
  end

  @impl PermissionService
  def list_team_members(slug) do
    with {:ok, groups} <- get("/tagged/team-member/groups"),
         {:ok, usernames} <- group_members(Enum.filter(groups, &(&1["tag_content"] == slug))) do
      {:ok,
       for username <- Enum.uniq(usernames) do
         admin? = get("/user/#{username}/permission/team-admin/scope/#{slug}") == {:ok, true}
         %{username: username, role: if(admin?, do: :admin, else: :member)}
       end}
    end
  end

  defp group_members(groups) do
    Enum.reduce_while(groups, {:ok, []}, fn group, {:ok, acc} ->
      case get("/group/#{group["group_domain"]}/#{group["group_id"]}/members") do
        {:ok, usernames} -> {:cont, {:ok, acc ++ usernames}}
        error -> {:halt, error}
      end
    end)
  end

  ## Cache

  defp lookup(%User{kth_id: kth_id}) when is_binary(kth_id) and kth_id != "" do
    case cached(kth_id) do
      {:fresh, data} -> data
      _ -> GenServer.call(__MODULE__, {:fetch, kth_id}, 15_000)
    end
  end

  defp lookup(_user), do: @empty

  # `{:fresh | :stale, data, failures}`, or nil when not cached.
  defp cached(kth_id) do
    case :ets.lookup(@table, kth_id) do
      [{_, data, expires_at, failures}] ->
        fresh? = is_integer(expires_at) and System.monotonic_time(:millisecond) < expires_at
        if fresh?, do: {:fresh, data}, else: {:stale, data, failures}

      [] ->
        nil
    end
  end

  @impl GenServer
  def init(_) do
    :ets.new(@table, [:named_table, :set, :protected, read_concurrency: true])
    Phoenix.PubSub.subscribe(Tiki.PubSub, @topic)
    # The last lookup error, logged only when it changes.
    {:ok, %{error: nil}}
  end

  @impl GenServer
  def handle_call({:fetch, kth_id}, _from, state) do
    case cached(kth_id) do
      # Fetched by an earlier caller while this one waited.
      {:fresh, data} -> {:reply, data, state}
      {:stale, data, failures} -> refresh(kth_id, data, failures, state)
      nil -> refresh(kth_id, @empty, 0, state)
    end
  end

  @impl GenServer
  def handle_info({:evict, kth_id}, state) do
    # Keep the data as the fallback for a Hive outage, but make it stale.
    :ets.update_element(@table, kth_id, {3, nil})
    {:noreply, state}
  end

  def handle_info(:clear, state) do
    :ets.delete_all_objects(@table)
    {:noreply, state}
  end

  defp refresh(kth_id, previous, failures, state) do
    {data, error} = fetch(kth_id, previous)

    failures = if error, do: failures + 1, else: 0

    expires_in =
      if error,
        do: Backoff.exponential(failures, base: @retry_base, max: @ttl),
        else: @ttl

    :ets.insert(
      @table,
      {kth_id, data, System.monotonic_time(:millisecond) + expires_in, failures}
    )

    if error && error != state.error do
      Logger.warning(
        "Hive lookup for #{kth_id} failed: #{inspect(error)}. Not logged again until this changes."
      )
    end

    {:reply, data, %{state | error: error}}
  end

  # Returns the data and the error, if any. When the permissions lookup fails,
  # the data is the last known; when only team memberships fail, permissions
  # are current and member roles stay as last known.
  defp fetch(kth_id, previous) do
    case get("/user/#{kth_id}/permissions") do
      {:ok, perms} when is_list(perms) ->
        permissions = for %{"id" => id, "scope" => nil} <- perms, do: id

        admin_of =
          for %{"id" => "team-admin", "scope" => slug} when is_binary(slug) <- perms,
              do: {slug, :admin}

        {member_of, error} = member_of(kth_id, previous)
        {%{permissions: permissions, team_roles: Enum.uniq(admin_of ++ member_of)}, error}

      other ->
        {previous, reason(other)}
    end
  end

  defp member_of(kth_id, previous) do
    case get("/tagged/team-member/memberships/#{kth_id}") do
      {:ok, groups} when is_list(groups) ->
        {for(
           %{"tag_content" => slug} when is_binary(slug) <- groups,
           do: {slug, :member}
         ), nil}

      other ->
        {for({_slug, :member} = role <- previous.team_roles, do: role),
         {:team_memberships, reason(other)}}
    end
  end

  defp reason({:ok, other}), do: {:unexpected, other}
  defp reason({:error, reason}), do: reason

  defp get(path) do
    Req.get(hive_url() <> path,
      headers: [{"Accept", "application/json"}, {"Authorization", "Bearer #{hive_api_token()}"}],
      retry: false,
      receive_timeout: 5_000
    )
    |> case do
      {:ok, %{status: 200, body: body}} -> {:ok, body}
      {:ok, %{status: status}} -> {:error, {:status, status}}
      error -> error
    end
  end

  def hive_url do
    Application.get_env(:tiki, :hive_url, "https://hive.datasektionen.se/api/v1")
  end

  defp hive_api_token do
    Application.get_env(:tiki, :hive_api_token)
  end
end
