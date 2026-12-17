defmodule Tiki.Events do
  @moduledoc """
  The Events context.
  """

  import Ecto.Query, warn: false
  alias Ecto.Multi
  alias Tiki.Repo

  alias Tiki.Accounts.Scope
  alias Tiki.Events.Event
  alias Tiki.Teams.Team

  @doc """
  Lists all events, hidden ones too, one page at a time. Only site admins see
  them; for anyone else the list is empty.

  Params: `q` (name), `date` (`upcoming`/`past`), `sort` (`date`, oldest first;
  newest first by default), `page`. Options: `:page_size`.

  ## Examples

      iex> list_events(scope, %{"q" => "gasque"}, page_size: 5)
      %Tiki.Repo.Page{entries: [%Event{}], page: 1, total_count: 1}
  """
  def list_events(%Scope{} = scope, params \\ %{}, opts \\ []) do
    Event
    |> scope_events(scope)
    |> filter_events(params)
    |> order_events(params)
    |> Repo.paginate(page: params["page"], page_size: opts[:page_size])
  end

  @doc """
  Lists the events of the scope's team, one page at a time. Empty without a
  team, or for someone who can't view its events. Same params and options as
  `list_events/3`.
  """
  def list_team_events(%Scope{} = scope, params \\ %{}, opts \\ []) do
    Event
    |> scope_team_events(scope)
    |> filter_events(params)
    |> order_events(params)
    |> Repo.paginate(page: params["page"], page_size: opts[:page_size])
  end

  @doc """
  Lists the events that aren't hidden, unpaginated. Same params as
  `list_events/3`, and `sort=-popularity` (most paid orders first).
  """
  def list_public_events(params \\ %{}) do
    from(e in Event, where: e.is_hidden != true)
    |> filter_events(params)
    |> order_events(params)
    |> Repo.all()
  end

  defp scope_events(query, scope) do
    if Tiki.Policy.authorize?(:tiki_view_all, scope), do: query, else: where(query, false)
  end

  defp scope_team_events(query, %Scope{team: %Team{} = team} = scope) do
    if Tiki.Policy.authorize?(:event_view, scope, team),
      do: where(query, [e], e.team_id == ^team.id),
      else: where(query, false)
  end

  defp scope_team_events(query, _scope), do: where(query, false)

  defp filter_events(query, params) do
    query
    |> filter_events_by_name(params["q"])
    |> filter_events_by_date(params["date"])
  end

  defp filter_events_by_name(query, term) when is_binary(term) and term != "" do
    pattern = "%" <> Repo.like_escape(term) <> "%"
    where(query, [e], ilike(e.name, ^pattern) or ilike(e.name_sv, ^pattern))
  end

  defp filter_events_by_name(query, _term), do: query

  # Upcoming: starts or ends in the future. Past: ended, or started with no end time.
  defp filter_events_by_date(query, "upcoming") do
    now = DateTime.utc_now()
    where(query, [e], e.start_time > ^now or e.end_time > ^now)
  end

  defp filter_events_by_date(query, "past") do
    now = DateTime.utc_now()
    where(query, [e], e.end_time < ^now or (e.start_time < ^now and is_nil(e.end_time)))
  end

  defp filter_events_by_date(query, _date), do: query

  defp order_events(query, %{"sort" => "date"}),
    do: order_by(query, asc: :start_time, asc: :id)

  defp order_events(query, %{"sort" => "-popularity"}) do
    paid =
      from o in Tiki.Orders.Order,
        where: o.status == :paid,
        group_by: o.event_id,
        select: %{event_id: o.event_id, count: count()}

    query
    |> join(:left, [e], p in subquery(paid), as: :paid, on: p.event_id == e.id)
    |> order_by([e, paid: p], desc: coalesce(p.count, 0), asc: e.id)
  end

  defp order_events(query, _params), do: order_by(query, desc: :start_time, desc: :id)

  @doc """
  Gets a single event.

  Raises `Ecto.NoResultsError` if the Event does not exist.

  ## Examples

      iex> get_event!(123)
      %Event{}

      iex> get_event!(456)
      ** (Ecto.NoResultsError)

  """
  def get_event!(id, opts \\ []) do
    base_query =
      from e in Event,
        where: e.id == ^id,
        join: t in assoc(e, :team),
        preload: [team: t]

    base_query
    |> preload_ticket_types(Keyword.get(opts, :preload_ticket_types, false))
    |> Repo.one!()
  end

  defp preload_ticket_types(query, false), do: query

  defp preload_ticket_types(query, true) do
    from e in query,
      left_join: tb in assoc(e, :ticket_batches),
      left_join: tt in assoc(tb, :ticket_types),
      left_join: r in assoc(tb, :releases),
      preload: [ticket_batches: {tb, ticket_types: tt, releases: r}]
  end

  @doc """
  Gets statistics for an event. Returns a map with stats. Current statistics:

  * `:total_sales`, total sales in SEK
  * `:tickets_sold` total tickets sold
  """
  def get_event_stats!(id) do
    orders =
      Tiki.Orders.order_stats_query()
      |> where([o], o.event_id == ^id)

    query =
      from o in subquery(orders),
        select: %{
          total_sales: coalesce(sum(o.order_price), 0),
          tickets_sold: coalesce(sum(o.ticket_count), 0)
        }

    Repo.one!(query)
  end

  @doc """
  Creates an event for the scope's team, with an empty default form. Requires
  `:event_create` on the team. The team comes from the scope: `team_id` in
  `attrs` is ignored.

  ## Examples

      iex> create_event(scope, %{field: value})
      {:ok, %Event{}}

      iex> create_event(scope, %{field: bad_value})
      {:error, %Ecto.Changeset{}}

      iex> create_event(member_scope, %{field: value})
      {:error, :unauthorized}

  """
  def create_event(%Scope{team: %Team{} = team} = scope, attrs) do
    with :ok <- Tiki.Policy.authorize(:event_create, scope.user, team) do
      multi =
        Multi.new()
        |> Multi.insert(:event, Event.changeset(%Event{team_id: team.id}, attrs),
          returning: [:id]
        )
        |> Multi.run(
          :default_form,
          fn _repo, %{event: event} -> Tiki.Forms.create_default_form(event.id) end
        )
        |> Multi.update(:update_event_form, fn %{event: event, default_form: form} ->
          Event.changeset(event, %{default_form_id: form.id})
        end)
        |> Repo.transaction()

      case multi do
        {:ok, %{update_event_form: event}} ->
          {:ok, event}

        {:error, :event, changeset, _} ->
          {:error, changeset}
      end
    end
  end

  def create_event(%Scope{team: nil}, _attrs), do: {:error, :unauthorized}

  @doc """
  Updates an event. Requires `:event_manage` on the event. Its team can't
  change: `team_id` is ignored.

  ## Examples

      iex> update_event(scope, event, %{field: new_value})
      {:ok, %Event{}}

      iex> update_event(scope, event, %{field: bad_value})
      {:error, %Ecto.Changeset{}}

  """
  def update_event(%Scope{} = scope, %Event{} = event, attrs) do
    with :ok <- Tiki.Policy.authorize(:event_manage, scope.user, event) do
      event
      |> Event.changeset(attrs)
      |> Repo.update()
    end
  end

  @doc """
  Deletes an event together with its ticket batches, ticket types, forms,
  releases and promo codes. Requires `:event_manage` on the event.

  Events that have orders can't be deleted, because orders, tickets and
  payments must be kept for bookkeeping. Returns `{:error, :has_orders}` then.

  ## Examples

      iex> delete_event(scope, event)
      {:ok, %Event{}}

      iex> delete_event(scope, event_with_orders)
      {:error, :has_orders}

  """
  def delete_event(%Scope{} = scope, %Event{} = event) do
    with :ok <- Tiki.Policy.authorize(:event_manage, scope.user, event) do
      Repo.transact(fn ->
        if Repo.exists?(from o in Tiki.Orders.Order, where: o.event_id == ^event.id) do
          {:error, :has_orders}
        else
          batch_ids =
            from b in Tiki.Tickets.TicketBatch, where: b.event_id == ^event.id, select: b.id

          # Ticket types reference both batches and forms without cascading, and
          # batches are only detached when an event is deleted, so remove them explicitly.
          Repo.delete_all(
            from t in Tiki.Tickets.TicketType, where: t.ticket_batch_id in subquery(batch_ids)
          )

          Repo.delete_all(from b in Tiki.Tickets.TicketBatch, where: b.event_id == ^event.id)

          Repo.delete(event)
        end
      end)
    end
  end

  @doc """
  Returns an `%Ecto.Changeset{}` for tracking event changes.

  ## Examples

      iex> change_event(event)
      %Ecto.Changeset{data: %Event{}}

  """
  def change_event(%Event{} = event, attrs \\ %{}) do
    Event.changeset(event, attrs)
  end

  @doc """
  Returns a list of all ticket types for an event.

  ## Examples

      iex> get_event_ticket_types(123)
      [%TicketType{}, ...]

  """
  def get_event_ticket_types(event_id) do
    query =
      from e in Event,
        join: tb in assoc(e, :ticket_batches),
        join: tt in assoc(tb, :ticket_types),
        where: e.id == ^event_id,
        select: tt

    Repo.all(query)
  end
end
