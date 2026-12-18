defmodule Tiki.Orders do
  @moduledoc """
  The Orders context.
  """

  use Gettext, backend: TikiWeb.Gettext

  import Ecto.Query, warn: false
  alias Tiki.Accounts
  alias Tiki.Accounts.Scope
  alias Tiki.Events.Event
  alias Tiki.Checkouts
  alias Tiki.Orders.OrderNotifier
  alias Ecto.Multi
  alias Phoenix.PubSub
  alias Tiki.Orders.Order
  alias Tiki.Orders.Ticket
  alias Tiki.Orders.AuditLog
  alias Tiki.Tickets
  alias Tiki.Repo
  alias Tiki.Forms.AnswerQuery

  alias Tiki.OrderHandler
  alias Tiki.Orders.CancelWorker

  @doc """
  Gets a single order.

  Raises `Ecto.NoResultsError` if the Order does not exist.

  ## Examples

      iex> get_order!(123)
      %Order{}

      iex> get_order!(456)
      ** (Ecto.NoResultsError)

  """
  def get_order!(id) do
    order_query()
    |> where([o], o.id == ^id)
    |> Repo.one!()
  end

  @doc """
  Gets a single order of the given event, like `get_order!/1`.

  Raises `Ecto.NoResultsError` if the order does not exist or belongs to
  another event.
  """
  def get_event_order!(event_id, id) do
    order_query()
    |> where([o], o.id == ^id and o.event_id == ^event_id)
    |> Repo.one!()
  end

  defp order_query(_opts \\ []) do
    from o in Order,
      join: e in assoc(o, :event),
      left_join: t in assoc(o, :tickets),
      left_join: tt in assoc(t, :ticket_type),
      left_join: u in assoc(o, :user),
      left_join: stc in assoc(o, :stripe_checkout),
      left_join: swc in assoc(o, :swish_checkout),
      preload: [
        tickets: {t, ticket_type: tt},
        user: u,
        stripe_checkout: stc,
        swish_checkout: swc,
        event: e
      ]
  end

  def get_order_logs(id) do
    Repo.all(from ol in AuditLog, where: ol.order_id == ^id, order_by: {:desc, ol.inserted_at})
  end

  @doc """
  Gets a single ticket.

  Raises `Ecto.NoResultsError` if the Ticket does not exist.

  ## Examples

      iex> get_ticket!(123)
      %Ticket{}

      iex> get_ticket!(456)
      ** (Ecto.NoResultsError)

  """
  def get_ticket!(id), do: Repo.one!(ticket_with_details_query(id))

  @doc """
  Gets a single ticket of the given event, like `get_ticket!/1`.

  Raises `Ecto.NoResultsError` if the ticket does not exist or belongs to
  another event.
  """
  def get_event_ticket!(event_id, id) do
    ticket_with_details_query(id)
    |> where([order: o], o.event_id == ^event_id)
    |> Repo.one!()
  end

  defp ticket_with_details_query(id) do
    from t in Ticket,
      where: t.id == ^id,
      join: tt in assoc(t, :ticket_type),
      join: o in assoc(t, :order),
      as: :order,
      join: u in assoc(o, :user),
      left_join: fr in assoc(t, :form_response),
      left_join: f in assoc(fr, :form),
      left_join: q in assoc(f, :questions),
      preload: [
        ticket_type: tt,
        order: {o, user: u},
        form_response: {fr, form: {f, questions: q}}
      ]
  end

  @doc """
  Toggles check in on a ticket in a ticket. Returns the ticket. Sets the checked in time to the current time.

  Options:
    * `:check_out` - If true, removes the checked in time from the ticket if it was previously checked in. Defaults to true.
  """
  def toggle_check_in(event_id, ticket_id, opts \\ []) do
    transaction =
      Repo.transaction(fn ->
        ticket =
          case tickets_query()
               |> where([t], t.id == ^ticket_id)
               |> Repo.one() do
            %Ticket{} = ticket -> ticket
            nil -> Repo.rollback(gettext("Ticket not found"))
          end

        if ticket.order.event_id != event_id,
          do: Repo.rollback(gettext("Ticket not valid for event"))

        case ticket.checked_in_at do
          nil ->
            Repo.update!(Ticket.changeset(ticket, %{checked_in_at: DateTime.utc_now()}))

          _ ->
            if Keyword.get(opts, :check_out, true),
              do: Repo.update!(Ticket.changeset(ticket, %{checked_in_at: nil})),
              else: Repo.rollback(gettext("Ticket already checked in"))
        end
      end)

    case transaction do
      {:ok, ticket} ->
        broadcast_ticket(ticket.order.event_id, ticket)
        {:ok, ticket}

      err ->
        err
    end
  end

  @doc """
  Reserves tickets for an event. Returns the order.

  ## Examples
      iex> reserve_tickets(123, %{12 => 2, 1 => 1, ...})
      {:ok, %Order{}}

      iex> reserve_tickets(232, %{12 => 0})
      {:error, "order must contain at least one ticket"}
  """
  def reserve_tickets(event_id, ticket_types) do
    with {:ok, order, ticket_types} <-
           OrderHandler.Worker.reserve_tickets(event_id, ticket_types) do
      Tiki.Workers.OrderTimeoutWorker.schedule(order)

      broadcast(order.event_id, {:tickets_updated, ticket_types})

      broadcast_order(order.id, :created, order)

      {:ok, order}
    else
      {:error, reason} -> {:error, reason}
    end
  end

  def reservation_timeout_minutes(), do: Tiki.Workers.OrderTimeoutWorker.timeout_minutes()

  @doc """
  Creates a held order for each winning signup and links it back to the signup
  via `order_id`. Status updates (drawn/lost/seeded), `drawn_at`, and `seed` are
  the caller's responsibility and must be committed separately.
  """
  def reserve_release_signups(event_id, winner_signup_ids) do
    OrderHandler.Worker.reserve_release_signups(event_id, winner_signup_ids)
  end

  @doc """
  Cancels a pending order if it exists. Does not modify paid or cancelled orders.
  Returns the order.

  ## Examples
      iex> cancel_order(%Order{})
      {:ok, %Order{}}

      iex> cancel_order(%Order{})
      {:error, reason}
  """
  def maybe_cancel_order(order_id) do
    multi =
      Multi.new()
      |> Multi.run(:order, fn repo, _changes ->
        case repo.one(from o in Order, where: o.id == ^order_id) do
          nil -> {:error, :not_found}
          %Order{} = order -> {:ok, order}
        end
      end)
      |> Multi.run(:transition_valid, fn _repo, %{order: order} ->
        Order.valid_transition?(order.status, :cancelled) |> wrap_bool("invalid transition")
      end)
      |> Multi.delete_all(:delete_tickets, fn %{order: order} ->
        from t in Ticket, where: t.order_id == ^order.id
      end)
      |> Multi.update(:order_failed, fn %{order: order} ->
        Order.changeset(order, %{status: :cancelled})
      end)
      |> Multi.run(:audit, fn _repo, %{order_failed: order} ->
        AuditLog.log(order.id, "order.cancelled", order)
      end)

    case Repo.transaction(multi) do
      {:ok, %{order_failed: order}} ->
        broadcast(
          order.event_id,
          {:tickets_updated, Tickets.get_available_ticket_types(order.event_id)}
        )

        broadcast_order(order.id, :cancelled, order)

        # Queue the Swish cancellation job if there's a Swish checkout
        CancelWorker.enqueue(order.id)

        {:ok, order}

      {:error, :order, :not_found, _} ->
        {:error, "order not found, nothing to cancel"}

      {:error, :transition_valid, _, _} ->
        {:error, "order is not cancellable"}

      _ ->
        {:error, "could not cancel reservation"}
    end
  end

  defp wrap_bool(bool, message) do
    case bool do
      true -> {:ok, :ok}
      false -> {:error, message}
    end
  end

  @doc """
  Initializes a checkout for an order. Returns the uptaded order with associated checkout.

  Can be provided with a user_id to associate the checkout with a user, or a user_data map
  to create a new user and associate the checkout with that user. The keys `name` and
  `email` are required.

  ## Examples

      iex> init_checkout(order, "credit_card", user_id: 123)
      {:ok, %Order{}}

      iex> init_checkout(order, "credit_card", %{name: "John Doe", email: "john@doe.com", locale: "sv"})
      {:ok, %Order{}}

  """

  def init_checkout(%Order{} = order, payment_method, %{name: name, email: email} = userdata) do
    locale = Map.get(userdata, :locale, "en")

    case Accounts.upsert_user_email(email, name, locale: locale) do
      {:ok, user} -> init_checkout(order, payment_method, user.id)
      {:error, reason} -> {:error, reason}
    end
  end

  def init_checkout(%Order{price: 0} = order, _payment_method, user_id)
      when is_integer(user_id) do
    with true <- Order.valid_transition?(order.status, :paid),
         {:ok, order} <- update_order(order, %{user_id: user_id, status: :paid}) do
      AuditLog.log(order.id, "order.checkout.free", order)

      confirm_order(order)

      {:ok, order}
    else
      {:error, reason} ->
        {:error, reason}

      false ->
        {:error, "cannot initiate checkout from order state"}
    end
  end

  def init_checkout(order, payment_method, user_id) when is_integer(user_id) do
    with true <- Order.valid_transition?(order.status, :checkout),
         {:ok, order} <- update_order(order, %{user_id: user_id, status: :checkout}),
         {:ok, checkout} <- create_payment(order, payment_method),
         order <- put_checkout(order, checkout) do
      AuditLog.log(order.id, "order.checkout.#{payment_method}", order)

      {:ok, order}
    else
      {:error, reason} ->
        {:error, reason}

      false ->
        {:error, "cannot initiate checkout from order state"}
    end
  end

  def init_checkout(_, _, _), do: {:error, "user_id or userdata is invalid"}

  defp update_order(%Order{} = order, attrs) do
    order
    |> Order.changeset(attrs)
    |> Repo.update()
  end

  defp create_payment(order, "credit_card"), do: Checkouts.create_stripe_payment_intent(order)

  defp create_payment(%Order{event: %Tiki.Events.Event{}} = order, "swish"),
    do: Checkouts.create_swish_payment_request(order)

  defp create_payment(_order, _), do: {:error, "not a valid payment method"}

  defp put_checkout(order, %Checkouts.SwishCheckout{} = checkout),
    do: Map.put(order, :swish_checkout, checkout)

  defp put_checkout(order, %Checkouts.StripeCheckout{} = checkout),
    do: Map.put(order, :stripe_checkout, checkout)

  @doc """
  Confirms an order after it has been paid. Returns the order. Does
  some stuff like sending emails, logging, and broadcasting the order
  over PubSub.
  """
  def confirm_order(%Order{status: :paid} = order) do
    order = get_order!(order.id)

    # Nothing to fill in for a single ticket bought by its attendee
    Tiki.Forms.autofill_response(order)

    # Send email confirmaiton
    OrderNotifier.deliver(order)
    # Audit log
    AuditLog.log(order.id, "order.paid", order)

    broadcast_order(order.id, :paid, order)

    # the event overview and the attendee list
    PubSub.broadcast(Tiki.PubSub, "event:#{order.event_id}:purchases", {:order_confirmed, order})

    broadcast(
      order.event_id,
      {:tickets_updated, Tickets.get_available_ticket_types(order.event_id)}
    )
  end

  @doc """
  Returns the orders for an event, ordered by most recent first.

  Options:
    * `:status` - The status of the orders to return.

  ## Examples

      iex> list_orders_for_event(event_id, status: [:paid])
      [%Order{tickets: [%Ticket{ticket_type: %TicketType{}}, ...], user: %User{}}, ...]
  """
  def list_orders_for_event(event_id, opts \\ []) do
    statuses = Keyword.get(opts, :status, Ecto.Enum.dump_values(Order, :status))

    order_query()
    |> where([o], o.event_id == ^event_id)
    |> where([o], o.status in ^statuses)
    |> order_by([o], desc: o.inserted_at)
    |> Repo.all()
  end

  @doc """
  Returns the orders for all events in a team, ordered by most recent first.

  Options:
    * `:limit` - The maximum number of tickets to return.
    * `:status` - The status of the orders to return.

  ## Examples

      iex> list_team_orders(event_id, limit: 10, status: [:paid])
      [%Order{tickets: [%Ticket{ticket_type: %TicketType{}}, ...], user: %User{}}, ...]
  """
  def list_team_orders(team_id, opts \\ []) do
    statuses = Keyword.get(opts, :status, Ecto.Enum.dump_values(Order, :status))

    order_query()
    |> where([o, e], e.team_id == ^team_id and o.status in ^statuses)
    |> order_by([o], desc: o.inserted_at)
    |> then(fn query ->
      case Keyword.get(opts, :limit) do
        nil -> query
        limit -> limit(query, ^limit)
      end
    end)
    |> Repo.all()
  end

  @doc """
  Lists the attendees (tickets) of an event, newest purchase first, with the
  ticket type, order, buyer and form response preloaded, and `name`/`email` taken
  from the ticket's details (or the buyer's).

  Empty unless the scope may view the event. `params` are the URL params; unknown
  keys and values are ignored:

    * `q` - attendee name (trigram) or part of the email; best match first
    * `ticket_type` - ticket type ids, comma separated (`id1,id2`)
    * `checked_in` - `yes` or `no`
    * `details` - `filled` or `missing`
    * `answer` - `%{question_id => [value]}` (`answer[96][]=a&answer[96][]=b`):
      answered any of the values, for every question given. A value is an option
      id, or the text of a free text (or "Other") answer, ignoring case.
    * `sort` - a column, `-` first for descending: one of `attendee_sorts/0`, or
      `q<question id>` for the answers (see `Tiki.Forms.AnswerQuery.order/2`)
    * `page` - page number, of `opts[:page_size]` rows

  ## Examples

      iex> list_attendees(scope, event, %{"q" => "Adr"})
      %Tiki.Repo.Page{entries: [%Ticket{name: "Adrian Salamon"}], total_count: 1}
  """
  def list_attendees(%Scope{} = scope, %Event{} = event, params \\ %{}, opts \\ []) do
    scope
    |> attendees_query(event, params)
    |> Repo.paginate(page: params["page"], page_size: opts[:page_size])
  end

  @doc """
  All the attendees matching `params`, as `list_attendees/4` lists them but
  without pages (`page` is ignored). For exports.
  """
  def list_all_attendees(%Scope{} = scope, %Event{} = event, params \\ %{}) do
    scope
    |> attendees_query(event, params)
    |> Repo.all()
  end

  defp attendees_query(scope, event, params) do
    tickets_query()
    |> scope_attendees(scope, event)
    |> filter_attendees(params)
    |> order_attendees(params)
  end

  defp scope_attendees(query, scope, event) do
    if Tiki.Policy.authorize?(:event_view, scope, event),
      do: where(query, [order: o], o.event_id == ^event.id),
      else: where(query, false)
  end

  defp filter_attendees(query, params) do
    Enum.reduce(params, query, fn
      {"q", term}, query when is_binary(term) and term != "" ->
        search_attendees(query, term)

      {"ticket_type", ids}, query when is_binary(ids) ->
        case ticket_type_ids(ids) do
          [] -> query
          ids -> where(query, [t], t.ticket_type_id in ^ids)
        end

      {"checked_in", "yes"}, query ->
        where(query, [t], not is_nil(t.checked_in_at))

      {"checked_in", "no"}, query ->
        where(query, [t], is_nil(t.checked_in_at))

      {"details", "filled"}, query ->
        where(query, [response: r], not is_nil(r.id))

      {"details", "missing"}, query ->
        where(query, [response: r], is_nil(r.id))

      {"answer", by_question}, query ->
        AnswerQuery.filter(query, by_question)

      _, query ->
        query
    end)
  end

  @doc """
  The ticket type ids in a `ticket_type` param (`id1,id2`), leaving out anything
  that isn't an id.
  """
  def ticket_type_ids(param) when is_binary(param) do
    param
    |> String.split(",", trim: true)
    |> Enum.flat_map(fn id ->
      case Ecto.UUID.cast(id) do
        {:ok, id} -> [id]
        :error -> []
      end
    end)
  end

  def ticket_type_ids(_param), do: []

  @doc """
  Counts the answers to `question` among the attendees matching `params` (see
  `list_attendees/4`), but for the question's own answer filter: how many each
  answer would add, as `[{value, label, count}]`.

    * select / multi select: each option, also with 0 (an archived one only if
      someone chose it), its id as `value`, in the form's order; then the
      "Other" answers, like free text.
    * free text: each answer in lower case as `value`, its most common spelling
      as `label`, most common first.

  Pass a localized question for localized labels. Empty unless the scope may
  view the event.
  """
  def count_answers(%Scope{} = scope, %Event{} = event, question, params \\ %{}) do
    others =
      case params do
        %{"answer" => %{} = answers} ->
          %{params | "answer" => Map.delete(answers, "#{question.id}")}

        params ->
          params
      end

    rows =
      tickets_query()
      |> scope_attendees(scope, event)
      |> filter_attendees(others)
      |> AnswerQuery.count(question.id)
      |> Repo.all()

    answer_counts(question, rows)
  end

  defp answer_counts(%{type: type} = question, rows) when type in [:select, :multi_select] do
    by_value = Map.new(rows, fn {value, _label, count} -> {value, count} end)
    option_ids = MapSet.new(question.options, &String.downcase(&1.id))

    # an archived option only when someone chose it
    options =
      for option <- question.options,
          count = Map.get(by_value, String.downcase(option.id), 0),
          Tiki.Forms.Option.active?(option) or count > 0,
          do: {option.id, option.label, count}

    others = Enum.reject(rows, &(elem(&1, 0) in option_ids))
    options ++ Enum.sort_by(others, &elem(&1, 2), :desc)
  end

  defp answer_counts(_question, rows), do: Enum.sort_by(rows, &elem(&1, 2), :desc)

  @attendee_sorts ~w(name purchased ticket_type checked_in)

  @doc "The columns the attendee list can be sorted by, `-` first for descending."
  def attendee_sorts, do: @attendee_sorts

  # A column header's sort wins; otherwise the best match when searching, else
  # the newest first.
  defp order_attendees(query, %{"sort" => sort} = params) when is_binary(sort) do
    {direction, column} =
      case sort do
        "-" <> column -> {:desc_nulls_last, column}
        column -> {:asc, column}
      end

    case by_column(direction, column) do
      nil -> order_attendees(query, Map.delete(params, "sort"))
      by_column -> order_by(query, ^(by_column ++ newest_first()))
    end
  end

  defp order_attendees(query, %{"q" => term}) when is_binary(term) and term != "" do
    order_by(query, [t, order: o, buyer: u, response: r],
      desc: fragment("word_similarity(?, COALESCE(?, ?))", ^term, r.attendee_name, u.full_name),
      desc: o.inserted_at,
      desc: t.id
    )
  end

  defp order_attendees(query, _params), do: order_by(query, ^newest_first())

  defp newest_first, do: [desc: dynamic([order: o], o.inserted_at), desc: dynamic([t], t.id)]

  # The order_by of a column, nil if there's no such column.
  defp by_column(direction, column) when column in @attendee_sorts,
    do: [{direction, column_value(column)}]

  defp by_column(direction, "q" <> question_id) do
    with {id, ""} <- Integer.parse(question_id),
         %Tiki.Forms.Question{} = question <- Repo.get(Tiki.Forms.Question, id) do
      AnswerQuery.order(direction, question)
    else
      _ -> nil
    end
  end

  defp by_column(_direction, _column), do: nil

  # the attendee's name, the buyer's if the ticket has no details yet
  defp column_value("name"),
    do:
      dynamic(
        [buyer: u, response: r],
        fragment("lower(COALESCE(?, ?))", r.attendee_name, u.full_name)
      )

  defp column_value("purchased"), do: dynamic([order: o], o.inserted_at)
  defp column_value("ticket_type"), do: dynamic([ticket_type: tt], tt.name)
  defp column_value("checked_in"), do: dynamic([t], t.checked_in_at)

  # Attendee name (the buyer's if the ticket has no details yet) by trigram word
  # similarity, or a part of the attendee (or buyer) email.
  # word_similarity(needle, haystack): with the arguments the other way round, short
  # search terms like "Adr" scored too low to match "Adrian Salamon" (GitHub #121).
  defp search_attendees(query, search_term) do
    email_pattern = "%" <> Repo.like_escape(search_term) <> "%"

    where(
      query,
      [buyer: u, response: r],
      fragment(
        "word_similarity(?, COALESCE(?, ?)) > 0.2",
        ^search_term,
        r.attendee_name,
        u.full_name
      ) or ilike(fragment("COALESCE(?, ?)", r.attendee_email, u.email), ^email_pattern)
    )
  end

  defp tickets_query() do
    from(t in Ticket,
      join: o in assoc(t, :order),
      as: :order,
      join: tt in assoc(t, :ticket_type),
      as: :ticket_type,
      join: u in assoc(o, :user),
      as: :buyer,
      left_join: fr in assoc(t, :form_response),
      as: :response,
      preload: [
        ticket_type: tt,
        order: {o, user: u},
        form_response: fr
      ],
      select_merge: %{
        name: fragment("COALESCE(?, ?)", fr.attendee_name, u.full_name),
        email: fragment("COALESCE(?, ?)", fr.attendee_email, u.email)
      }
    )
  end

  def order_stats_query() do
    from o in Order,
      where: o.status == :paid,
      join: t in assoc(o, :tickets),
      group_by: o.id,
      select: %{
        order_price: o.price,
        ticket_count: count(t.id)
      }
  end

  @doc """
  Lists all orders for a user. Options:

    * `:status` - The status of the orders to return.

  ## Examples

      iex> list_orders_for_user(user_id, status: [:paid])
      [%Order{tickets: [%Ticket{ticket_type: %TicketType{}}, ...], user: %User{}}, ...]
  """
  def list_orders_for_user(user_id, opts \\ []) do
    statuses = Keyword.get(opts, :status, Ecto.Enum.dump_values(Order, :status))

    order_query()
    |> where([o], o.user_id == ^user_id)
    |> where([o], o.status in ^statuses)
    |> order_by([o], desc: o.inserted_at)
    |> Repo.all()
  end

  def broadcast_order(order_id, :created, order) do
    PubSub.broadcast(Tiki.PubSub, "order:#{order_id}", {:created, order})
  end

  def broadcast_order(order_id, :cancelled, order) do
    PubSub.broadcast(Tiki.PubSub, "order:#{order_id}", {:cancelled, order})
  end

  def broadcast_order(order_id, :paid, order) do
    PubSub.broadcast(Tiki.PubSub, "order:#{order_id}", {:paid, order})
  end

  def broadcast(event_id, message) do
    PubSub.broadcast(Tiki.PubSub, "event:#{event_id}", message)
  end

  def broadcast_ticket(event_id, ticket) do
    PubSub.broadcast(Tiki.PubSub, "event:#{event_id}:tickets", {:ticket_updated, ticket})
  end

  def subscribe(event_id, :purchases) do
    PubSub.subscribe(Tiki.PubSub, "event:#{event_id}:purchases")
  end

  def subscribe(event_id, :tickets) do
    PubSub.subscribe(Tiki.PubSub, "event:#{event_id}:tickets")
  end

  def subscribe_to_order(order_id) do
    PubSub.subscribe(Tiki.PubSub, "order:#{order_id}")
  end

  def subscribe(event_id) do
    PubSub.subscribe(Tiki.PubSub, "event:#{event_id}")
  end

  def unsubscribe(event_id) do
    PubSub.unsubscribe(Tiki.PubSub, "event:#{event_id}")
  end

  @doc """
  Changes the ticket type of a ticket.

  Validates that:
  - The new ticket type exists and belongs to the same event
  - Changing the ticket type doesn't violate ticket batch limits
  - The user has permission to make this change

  Returns {:ok, ticket} on success or {:error, reason} on failure.

  ## Examples

      iex> change_ticket_type(scope, ticket_id, new_ticket_type_id)
      {:ok, %Ticket{}}

      iex> change_ticket_type(scope, ticket_id, invalid_ticket_type_id)
      {:error, "ticket type does not belong to the same event"}
  """
  def change_ticket_type(%Scope{} = scope, ticket_id, new_ticket_type_id) do
    multi =
      Multi.new()
      |> Multi.run(:ticket, fn repo, _ ->
        case repo.one(
               from t in Ticket,
                 where: t.id == ^ticket_id,
                 join: tt in assoc(t, :ticket_type),
                 join: o in assoc(t, :order),
                 join: e in assoc(o, :event),
                 preload: [ticket_type: tt, order: {o, event: e}]
             ) do
          nil -> {:error, gettext("ticket not found")}
          ticket -> {:ok, ticket}
        end
      end)
      |> Multi.run(:authorize, fn _repo, %{ticket: ticket} ->
        case Tiki.Policy.authorize(:event_manage, scope.user, ticket.order.event) do
          :ok -> {:ok, :authorized}
          {:error, _} -> {:error, :unauthorized}
        end
      end)
      |> Multi.run(:new_ticket_type, fn repo, %{ticket: ticket} ->
        case repo.one(
               from tt in Tickets.TicketType,
                 where: tt.id == ^new_ticket_type_id,
                 join: tb in assoc(tt, :ticket_batch),
                 where: tb.event_id == ^ticket.order.event_id,
                 preload: [ticket_batch: tb]
             ) do
          nil -> {:error, gettext("ticket type does not belong to the same event")}
          new_ticket_type -> {:ok, new_ticket_type}
        end
      end)
      |> Multi.run(:validate_limits, fn _repo,
                                        %{
                                          ticket: ticket,
                                          new_ticket_type: new_ticket_type
                                        } ->
        old_ticket_type = ticket.ticket_type

        if old_ticket_type.id == new_ticket_type.id do
          {:error, gettext("ticket type is already set to this value")}
        else
          validate_ticket_type_change(
            ticket.order.event_id,
            old_ticket_type.id,
            new_ticket_type.id
          )
        end
      end)
      |> Multi.update(:updated_ticket, fn %{ticket: ticket, new_ticket_type: new_ticket_type} ->
        Ticket.changeset(ticket, %{
          ticket_type_id: new_ticket_type.id,
          price: new_ticket_type.price
        })
      end)
      |> Multi.run(:audit, fn _repo,
                              %{
                                ticket: old_ticket,
                                updated_ticket: ticket,
                                new_ticket_type: new_ticket_type
                              } ->
        old_ticket_type = old_ticket.ticket_type

        AuditLog.log(ticket.order_id, "ticket.type_changed", %{
          ticket_id: ticket.id,
          old_ticket_type: %{id: old_ticket_type.id, name: old_ticket_type.name},
          new_ticket_type: %{id: new_ticket_type.id, name: new_ticket_type.name},
          changed_by: scope.user.id
        })
      end)

    case Repo.transaction(multi) do
      {:ok, %{updated_ticket: ticket, ticket: original_ticket}} ->
        event_id = original_ticket.order.event_id

        broadcast(
          event_id,
          {:tickets_updated, Tickets.get_available_ticket_types(event_id)}
        )

        # with the new ticket type and the attendee name, like the lists show it
        broadcast_ticket(
          event_id,
          tickets_query() |> where([t], t.id == ^ticket.id) |> Repo.one!()
        )

        {:ok, get_ticket!(ticket.id)}

      {:error, :authorize, :unauthorized, _} ->
        {:error, :unauthorized}

      {:error, _step, error, _} ->
        {:error, error}
    end
  end

  defp validate_ticket_type_change(event_id, _old_ticket_type_id, new_ticket_type_id) do
    ticket_types = Tickets.get_available_ticket_types(event_id)

    new_tt = Enum.find(ticket_types, &(&1.id == new_ticket_type_id))

    cond do
      is_nil(new_tt) ->
        {:error, gettext("new ticket type not found")}

      new_tt.available < 0 ->
        {:error, gettext("not enough tickets available for the new ticket type")}

      true ->
        {:ok, :valid}
    end
  end
end
