defmodule Tiki.Events do
  @moduledoc """
  The Events context.
  """

  import Ecto.Query, warn: false
  alias Ecto.Multi
  alias Tiki.Repo

  alias Tiki.Events.Event

  @doc """
  Returns the list of events.

  ## Examples

      iex> list_events(limit: 10)
      [%Event{}, ...]

  """
  def list_events(opts \\ []) do
    limit = Keyword.get(opts, :limit, nil)

    q = from e in Event, order_by: [desc: e.start_time]
    q = if limit, do: limit(q, ^limit), else: q

    Repo.all(q)
  end

  @doc """
  Returns all publically visible events.
  """
  def list_public_events(opts \\ []) do
    filters = Keyword.get(opts, :filters, {})
    sort_by = Keyword.get(opts, :sort_by, :id)

    query =
      from(e in Event,
        left_join: o in assoc(e, :orders),
        where: e.is_hidden != true,
        group_by: e.id
      )
      |> where(^filter_where(filters))

    query =
      if sort_by == :popularity do
        order_by(query, [e, o], desc: count(o.id) |> filter(o.status == :paid))
      else
        order_by(query, ^sort_by)
      end

    query
    |> Repo.all()
  end

  defp filter_where(filter) do
    case filter do
      {:and, filters1, filters2} ->
        dynamic([t], ^filter_where(filters1) and ^filter_where(filters2))

      {:or, filters1, filters2} ->
        dynamic([t], ^filter_where(filters1) or ^filter_where(filters2))

      {key, value, operator} ->
        case operator do
          :eq -> dynamic([t], field(t, ^key) == ^value)
          :lt -> dynamic([t], field(t, ^key) < ^value)
          :gt -> dynamic([t], field(t, ^key) > ^value)
        end

      {key, operator} ->
        case operator do
          :is_nil -> dynamic([t], is_nil(field(t, ^key)))
        end

      {} ->
        dynamic(true)
    end
  end

  @doc """
  Returns the list of events, filtered by team.

  ## Examples

      iex> list_events()
      [%Event{}, ...]

  """
  def list_team_events(team_id) do
    Repo.all(from e in Event, where: e.team_id == ^team_id, order_by: [desc: e.start_time])
  end

  @doc """
  Searches for events by name.

  ## Examples

      iex> search_events("test")
      [%Event{}, ...]

  """
  def search_events(query) do
    search_term = "%#{query}%"

    Repo.all(
      from e in Event,
        where:
          ilike(e.name, ^search_term) or
            ilike(e.name_sv, ^search_term),
        limit: 25,
        order_by: [desc: e.start_time]
    )
  end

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
  Creates an event.

  ## Examples

      iex> create_event(%{field: value})
      {:ok, %Event{}}

      iex> create_event(%{field: bad_value})
      {:error, %Ecto.Changeset{}}

  """
  def create_event(attrs \\ %{}) do
    multi =
      Multi.new()
      |> Multi.insert(:event, Event.changeset(%Event{}, attrs), returning: [:id])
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

  @doc """
  Updates a event.

  ## Examples

      iex> update_event(event, %{field: new_value})
      {:ok, %Event{}}

      iex> update_event(event, %{field: bad_value})
      {:error, %Ecto.Changeset{}}

  """
  def update_event(%Event{} = event, attrs) do
    event
    |> Event.changeset(attrs)
    |> Repo.update()
  end

  @doc """
  Deletes an event together with its ticket batches, ticket types, forms,
  releases and promo codes.

  Events that have orders can't be deleted, because orders, tickets and
  payments must be kept for bookkeeping. Returns `{:error, :has_orders}` then.

  ## Examples

      iex> delete_event(event)
      {:ok, %Event{}}

      iex> delete_event(event_with_orders)
      {:error, :has_orders}

  """
  def delete_event(%Event{} = event) do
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
