defmodule Tiki.Forms do
  @moduledoc """
  The Forms context.
  """

  import Ecto.Query, warn: false
  use Gettext, backend: TikiWeb.Gettext
  alias Tiki.Accounts.Scope
  alias Tiki.Events.Event
  alias Tiki.Orders
  alias Tiki.Policy
  alias Tiki.Repo

  alias Tiki.Forms.Answer
  alias Tiki.Forms.Form
  alias Tiki.Forms.Question
  alias Tiki.Forms.Response

  # Form answers are anonymised this many days after the event ends, but never
  # before anonymize_from, so organizers have time to learn about it. The tests
  # set an earlier anonymize_from, to have events that are already anonymised.
  @retention_days 30
  @anonymize_from ~D[2027-02-01]

  @default_form_attrs %{
    description: "We need some information to organize our event",
    description_sv: "Vi behöver några information för att organisera vårt evenemang",
    name: "Default form",
    name_sv: "Standardformulär"
  }

  @doc """
  The date the answers to an event's forms are anonymised: #{@retention_days} days
  after the event ends (or starts, if it has no end time), and never before
  #{@anonymize_from}.
  """
  def anonymization_date(%Event{} = event) do
    date =
      (event.end_time || event.start_time)
      |> DateTime.add(@retention_days, :day)
      |> DateTime.to_date()

    Enum.max([date, Application.get_env(:tiki, :forms_anonymize_from, @anonymize_from)], Date)
  end

  @doc """
  Whether the event's answers have been anonymised (by `anonymize_responses/1`).
  They are then no longer linked to tickets, so pages stop asking attendees to
  fill them in.
  """
  def anonymized?(%Event{form_answers_anonymized_at: at}), do: not is_nil(at)

  @doc """
  The events past their `anonymization_date/1` that aren't anonymised yet. Once
  they are, no responses can be saved (see `save_response/2`), so each event is
  anonymised once.
  """
  def events_to_anonymize do
    # A day of slack: the query compares times, anonymization_date/1 dates.
    from(e in Event,
      where: is_nil(e.form_answers_anonymized_at),
      where: coalesce(e.end_time, e.start_time) < ago(^(@retention_days - 1), "day")
    )
    |> Repo.all()
    |> Enum.filter(&(Date.compare(Date.utc_today(), anonymization_date(&1)) != :lt))
  end

  @doc """
  Anonymises the responses of an event's forms, unless that's already done.

  Each response is replaced by a new row without a ticket, attendee name, email or
  consent. It keeps the answers that can't identify anyone: every answer to a
  question that isn't sensitive, and the chosen options of sensitive questions.
  Free text of sensitive questions (including "Other") and answers to email
  questions are deleted. The new rows are inserted in random order with fresh ids
  and timestamps, so they can't be matched to tickets by order or time.

  Orders, tickets and payments are not touched: they are kept for bookkeeping.
  The event's `form_answers_anonymized_at` is set to now. The event row is locked
  first, so a response saved at the same time is either anonymised or refused.
  """
  def anonymize_responses(%Event{id: event_id}) do
    Repo.transaction(fn ->
      if anonymized_at(event_id),
        do: Repo.rollback(:already_anonymized),
        else: do_anonymize_responses(event_id)
    end)
  end

  defp do_anonymize_responses(event_id) do
    responses =
      Repo.all(
        from r in Response,
          join: f in assoc(r, :form),
          where: f.event_id == ^event_id,
          preload: [form: :questions]
      )

    Repo.delete_all(from r in Response, where: r.id in ^Enum.map(responses, & &1.id))
    now = DateTime.utc_now(:second)

    for response <- Enum.shuffle(responses) do
      Repo.insert!(%Response{
        form_id: response.form_id,
        answers: anonymous_answers(response),
        anonymized_at: now
      })
    end

    Repo.update_all(from(e in Event, where: e.id == ^event_id),
      set: [form_answers_anonymized_at: now]
    )

    length(responses)
  end

  # The event's form_answers_anonymized_at, with the event row locked until the
  # transaction ends, so anonymising and saving a response never overlap.
  defp anonymized_at(event_id) do
    Repo.one!(
      from e in Event,
        where: e.id == ^event_id,
        lock: "FOR UPDATE",
        select: e.form_answers_anonymized_at
    )
  end

  # Saves a response unless the event's answers are anonymised.
  defp save_unless_anonymized(event_id, fun) do
    Repo.transact(fn ->
      if anonymized_at(event_id), do: {:error, :anonymized}, else: fun.()
    end)
  end

  defp anonymous_answers(%Response{form: form, answers: answers}) do
    questions = Map.new(form.questions, &{&1.id, &1})

    for answer <- answers,
        question = questions[answer.question_id],
        question && question.type not in [:email, :attendee_name],
        values = anonymous_values(question, answer.values),
        values != [] do
      %Answer{question_id: question.id, values: values}
    end
  end

  defp anonymous_values(%Question{sensitive: false}, values), do: values
  defp anonymous_values(%Question{type: :checkbox}, values), do: values

  # Only the chosen options: any other value is "Other" free text.
  defp anonymous_values(%Question{type: type} = question, values)
       when type in [:select, :multi_select] do
    option_ids = Enum.map(question.options, & &1.id)
    Enum.filter(values, &(&1 in option_ids))
  end

  defp anonymous_values(%Question{}, _values), do: []

  @doc """
  Returns all forms for an event.

  ## Examples

      iex> list_forms_for_event(123)
      [%Form{}, ...]

      iex> list_forms_for_event(456)
      []

  """
  def list_forms_for_event(event_id) do
    Repo.all(from f in Form, where: f.event_id == ^event_id)
  end

  @doc """
  The questions that aren't archived of the forms the event's ticket types use,
  localized, form by form in their order. The attendee list shows them as
  columns. Empty for a scope that may not view the event.
  """
  def list_event_questions(%Scope{} = scope, %Event{} = event) do
    form_ids =
      from tt in Tiki.Tickets.TicketType,
        join: b in assoc(tt, :ticket_batch),
        where: b.event_id == ^event.id,
        select: tt.form_id

    from(q in Question,
      where: q.form_id in subquery(form_ids) and is_nil(q.archived_at),
      order_by: [q.form_id, q.position, q.id]
    )
    |> scope_event_questions(scope, event)
    |> Repo.all()
    |> Tiki.Localizer.localize()
  end

  defp scope_event_questions(query, scope, event) do
    if Policy.authorize?(:event_view, scope, event), do: query, else: where(query, false)
  end

  @doc """
  An answer of a response as text, or nil when there's none.
  """
  def answer_text(nil, _question), do: nil

  def answer_text(%Response{answers: answers}, %Question{} = question) do
    case Enum.find(answers, &(&1.question_id == question.id)) do
      %Answer{values: [_ | _]} = answer -> question |> display_values(answer) |> Enum.join(", ")
      _ -> nil
    end
  end

  @doc """
  Gets a single form, including all its questions.

  Raises `Ecto.NoResultsError` if the Form does not exist.

  ## Examples

      iex> get_form!(123)
      %Form{}

      iex> get_form!(456)
      ** (Ecto.NoResultsError)

  """
  def get_form!(id) do
    Repo.one!(
      from f in Form,
        where: f.id == ^id,
        left_join: q in assoc(f, :questions),
        order_by: [asc: q.position, asc: q.id],
        preload: [questions: q]
    )
  end

  @doc """
  Gets a form with only its active (non-archived) questions, in position order.
  Used by the form builder and by the attendee-facing form.
  """
  def get_active_form!(id) do
    Repo.one!(
      from f in Form,
        where: f.id == ^id,
        left_join: q in assoc(f, :questions),
        on: is_nil(q.archived_at),
        order_by: [asc: q.position, asc: q.id],
        preload: [questions: q]
    )
  end

  @doc """
  Creates a form for `event`. Requires `:event_manage` on the event.

  ## Examples

      iex> create_form(scope, event, %{field: value})
      {:ok, %Form{}}

      iex> create_form(scope, event, %{field: bad_value})
      {:error, %Ecto.Changeset{}}

      iex> create_form(bad_scope, event, %{field: value})
      {:error, :unauthorized}

  """
  def create_form(%Scope{} = scope, %Event{} = event, attrs \\ %{}) do
    with :ok <- Policy.authorize(:event_manage, scope.user, event) do
      create_form_unchecked(event.id, attrs)
    end
  end

  @doc """
  Creates a default form for an event. Called without authorization.
  """
  def create_default_form(event_id), do: create_form_unchecked(event_id, @default_form_attrs)

  defp create_form_unchecked(event_id, attrs) when is_binary(event_id) do
    %Form{event_id: event_id}
    |> Form.changeset(attrs)
    |> Repo.insert()
  end

  @doc """
  Updates a form. Requires `:event_manage` on the form's own event.

  ## Examples

      iex> update_form(scope, form, %{field: new_value})
      {:ok, %Form{}}

      iex> update_form(scope, form, %{field: bad_value})
      {:error, %Ecto.Changeset{}}

      iex> update_form(bad_scope, form, %{field: new_value})
      {:error, :unauthorized}

  """
  def update_form(%Scope{} = scope, %Form{} = form, attrs) do
    with :ok <- authorize_form(scope, :event_manage, form) do
      form
      |> Form.changeset(attrs)
      |> Form.archive_removed_questions()
      |> Repo.update()
    end
  end

  @doc """
  Deletes a form. Requires `:event_manage` on the form's own event, so a form
  can't be deleted through another event's admin pages.

  Returns an error changeset if a ticket type still uses the form, or if anyone
  has responded to it: responses are never deleted along with their form.

  ## Examples

      iex> delete_form(scope, form)
      {:ok, %Form{}}

      iex> delete_form(scope, form_used_by_a_ticket_type)
      {:error, %Ecto.Changeset{}}

      iex> delete_form(bad_scope, form)
      {:error, :unauthorized}

  """
  def delete_form(%Scope{} = scope, %Form{} = form) do
    with :ok <- authorize_form(scope, :event_manage, form) do
      form
      |> Ecto.Changeset.change()
      |> Ecto.Changeset.no_assoc_constraint(:ticket_types,
        name: :ticket_types_form_id_fkey,
        message: "is used by one or more ticket types"
      )
      |> Ecto.Changeset.no_assoc_constraint(:responses,
        name: :form_responses_form_id_fkey,
        message: "has responses"
      )
      |> Repo.delete()
    end
  end

  # Authorizes against the event the form belongs to, never an event passed in
  # by the caller.
  defp authorize_form(%Scope{} = scope, action, %Form{event_id: event_id}) do
    Policy.authorize(action, scope.user, Tiki.Events.get_event!(event_id))
  end

  @doc """
  Returns an `%Ecto.Changeset{}` for tracking form changes.

  ## Examples

      iex> change_form(form)
      %Ecto.Changeset{data: %Form{}}

  """
  def change_form(%Form{} = form, attrs \\ %{}) do
    Form.changeset(form, attrs)
  end

  @doc """
  Returns the changeset for a response to `form`: the changeset that is both
  rendered and saved.

  The response is pre-filled with one answer per active question, in position
  order. Answers to archived questions are dropped, so they are removed the
  next time the attendee submits. The form must have its questions loaded
  (use `get_active_form!/1`).
  """
  def change_response(%Form{} = form, %Response{} = response, params \\ %{}) do
    active = active_questions(form)
    questions_by_id = Map.new(active, &{&1.id, &1})
    existing = Map.new(response.answers, &{&1.question_id, &1})

    answers = Enum.map(active, &(existing[&1.id] || %Answer{question_id: &1.id}))
    response = %{response | answers: answers}

    Response.changeset(response, fill_missing_answers(params, active), questions_by_id)
  end

  # A forged or partial submission must not skip validation of a question just
  # because its answer was left out of the params.
  defp fill_missing_answers(params, _active) when params == %{}, do: params

  defp fill_missing_answers(params, active) do
    given = params |> Map.get("answers", %{}) |> normalize_answers()

    present =
      MapSet.new(given, fn {_, a} -> to_string(Map.get(a, "question_id")) end)

    missing =
      for q <- active, not MapSet.member?(present, to_string(q.id)), into: %{} do
        {"missing-#{q.id}", %{"question_id" => to_string(q.id), "values" => []}}
      end

    Map.put(params, "answers", Map.merge(Map.new(given), missing))
  end

  defp normalize_answers(answers) when is_map(answers), do: Enum.to_list(answers)

  defp normalize_answers(answers) when is_list(answers),
    do: Enum.with_index(answers, fn a, i -> {"#{i}", a} end)

  defp normalize_answers(_), do: []

  defp active_questions(%Form{questions: questions}) do
    questions |> Enum.reject(& &1.archived_at) |> Enum.sort_by(&{&1.position, &1.id})
  end

  @doc """
  Saves the response of a ticket, creating it or updating the existing one.

  A response always belongs to the form it was first answered on, so changing
  the form of a ticket type only affects tickets without a response.

  Returns `{:error, :anonymized}` once the event's answers are anonymised.
  """
  def save_response(%Orders.Ticket{} = ticket, params) do
    {form, response} = form_and_response(ticket)

    save_unless_anonymized(form.event_id, fn ->
      form
      |> change_response(response, params)
      |> Repo.insert_or_update()
    end)
  end

  @doc """
  Creates the response for a paid order's only ticket from the buyer's name and
  email, when there is nothing else for the attendee to fill in: the form has no
  active questions at all. A form with any question, even an optional one, is
  left for the buyer to fill in, otherwise they would never be asked it.

  Only orders with exactly one ticket are filled in. Does nothing if the ticket already has a
  response, or the event's answers are anonymised. Returns `{:ok, %Response{}}` or `:skip`.

  The order needs its `:user` and `tickets: :ticket_type` preloaded.
  """
  def autofill_response(%Orders.Order{
        tickets: [%Orders.Ticket{ticket_type: %{form_id: form_id}} = ticket],
        user: %{} = user
      })
      when not is_nil(form_id) do
    form = get_active_form!(form_id)

    with [] <- form.questions,
         name when is_binary(name) and name != "" <- user.full_name,
         email when is_binary(email) and email != "" <- user.email,
         {:ok, %Response{id: id} = response} when not is_nil(id) <-
           save_unless_anonymized(form.event_id, fn ->
             %Response{form_id: form.id, ticket_id: ticket.id}
             |> Response.changeset(%{attendee_name: name, attendee_email: email}, %{})
             |> Repo.insert(on_conflict: :nothing, conflict_target: :ticket_id)
           end) do
      {:ok, response}
    else
      _ -> :skip
    end
  end

  def autofill_response(_order), do: :skip

  @doc """
  Returns true if the order has a ticket without a response.
  """
  def order_missing_details?(order_id) do
    Repo.exists?(
      from t in Orders.Ticket,
        left_join: r in assoc(t, :form_response),
        where: t.order_id == ^order_id and is_nil(r.id)
    )
  end

  @doc """
  Returns the ids of the forms among `form_ids` that have an active required question.
  """
  def forms_with_required_questions(form_ids) do
    from(q in Question,
      where: q.form_id in ^Enum.uniq(form_ids) and q.required and is_nil(q.archived_at),
      distinct: true,
      select: q.form_id
    )
    |> Repo.all()
    |> MapSet.new()
  end

  @doc """
  The form and response a ticket's attendee should see: the form of the existing
  response if there is one, otherwise the ticket type's form. The response is a
  new, unsaved `%Response{}` when the ticket has none.
  """
  def form_and_response(%Orders.Ticket{} = ticket) do
    ticket = Repo.preload(ticket, [:ticket_type, :form_response], force: true)

    case ticket.form_response do
      nil ->
        form = get_active_form!(ticket.ticket_type.form_id)
        {form, %Response{form_id: form.id, ticket_id: ticket.id}}

      response ->
        {get_active_form!(response.form_id), response}
    end
  end

  @doc """
  The answers of a response as `[%{question: question, values: [display_value]}]`,
  in question position order.

  The response needs its `:form` and the form's `:questions` preloaded. Answers
  whose question no longer exists are skipped, answers to archived questions are
  left out unless `include_archived: true` is passed (use that for admin views).
  Pass localized questions to get localized option labels.
  """
  def answer_rows(%Response{} = response, opts \\ []) do
    include_archived? = Keyword.get(opts, :include_archived, false)
    answers = Map.new(response.answers, &{&1.question_id, &1})

    for question <- Enum.sort_by(response.form.questions, &{&1.position, &1.id}),
        include_archived? or is_nil(question.archived_at),
        answer = answers[question.id],
        answer.values != [] do
      question = Tiki.Localizer.localize(question)
      %{question: question, values: display_values(question, answer)}
    end
  end

  @doc """
  The values of an answer as shown to people: option ids become option labels,
  any other value (an "Other" answer, or an option that was removed) is shown as
  is. A checkbox shows as Yes or No.
  """
  def display_values(%Question{type: :checkbox}, %Answer{values: values}) do
    if "true" in values, do: [gettext("Yes")], else: [gettext("No")]
  end

  def display_values(%Question{type: type} = question, %Answer{values: values})
      when type in [:select, :multi_select] do
    labels = Map.new(question.options, &{&1.id, &1.label})
    Enum.map(values, &Map.get(labels, &1, &1))
  end

  def display_values(%Question{}, %Answer{values: values}), do: values

  @doc """
  Counts the answers to each question of a form, as
  `%{question_id => [{display_value, count}]}` with the most common first.
  The form needs its questions and responses loaded. Answers to unknown
  questions are skipped. Pass a localized form to get localized labels.
  """
  def summarize(%Form{} = form) do
    questions = Map.new(form.questions, &{&1.id, &1})

    form.responses
    |> Enum.flat_map(& &1.answers)
    |> Enum.filter(&Map.has_key?(questions, &1.question_id))
    |> Enum.group_by(& &1.question_id, &display_values(questions[&1.question_id], &1))
    |> Map.new(fn {question_id, values} ->
      counts = values |> List.flatten() |> Enum.frequencies() |> Enum.sort_by(&elem(&1, 1), :desc)
      {question_id, counts}
    end)
  end

  @doc """
  Returns a list of all rsponses for a form.
  """
  def list_responses!(form_id) do
    form_responses_query()
    |> where([f], f.id == ^form_id)
    |> Repo.one!()
  end

  @doc """
  Exports all form answers for an event to a zip of csv files. Returns a tuple of
  the file name, and the binary of the zip file. Requires `:event_view` on the event.
  """
  def export_event_forms(%Scope{} = scope, %Event{} = event) do
    with :ok <- Policy.authorize(:event_view, scope.user, event) do
      do_export_event_forms(event)
    end
  end

  defp do_export_event_forms(%Event{id: event_id} = event) do
    # TODO: Refactor this to stream/chunk the results if this is too slow/consumes too much memory

    forms =
      form_responses_query()
      |> where([f], f.event_id == ^event_id)
      |> join(:left, [_, fr], t in assoc(fr, :ticket))
      |> join(:left, [..., t], tt in assoc(t, :ticket_type))
      |> join(:left, [..., t, _], o in assoc(t, :order))
      |> join(:left, [..., o], u in assoc(o, :user))
      |> preload([_, fr, _, t, tt, o, u],
        responses: {fr, ticket: {t, ticket_type: tt, order: {o, user: u}}}
      )
      |> Repo.all()
      |> Enum.map(fn form ->
        # Archived questions are only exported if someone answered them.
        # Responses store an (empty) answer for every question, so only count real ones.
        answered_ids =
          for response <- form.responses,
              answer <- response.answers,
              answer.values != [],
              into: MapSet.new(),
              do: answer.question_id

        questions =
          Enum.filter(form.questions, &(is_nil(&1.archived_at) or &1.id in answered_ids))

        header =
          [
            "Order id",
            "Order name",
            "Order email",
            "Ticket type",
            "Attendee name",
            "Attendee email"
            | Enum.map(questions, &Question.display_name/1)
          ]

        rows =
          Enum.map(form.responses, fn response ->
            answers = Map.new(response.answers, &{&1.question_id, &1})

            order_cells(response) ++
              [
                response.attendee_name,
                response.attendee_email
                | Enum.map(questions, fn question ->
                    case answers[question.id] do
                      nil -> ""
                      answer -> display_values(question, answer) |> Enum.join(", ")
                    end
                  end)
              ]
          end)

        csv =
          [header | rows]
          |> Enum.map(fn row -> Enum.map(row, &csv_cell/1) end)
          |> NimbleCSV.RFC4180.dump_to_iodata()
          |> IO.iodata_to_binary()

        # Prefixed with the id: two forms may have the same name.
        {String.to_charlist("#{form.id}-#{safe_file_name(form.name)}-responses.csv"), csv}
      end)

    # Also export all tickets that have not gotten a form response. Once the answers
    # are anonymised no response has a ticket, so the list would hold every ticket.
    files = if anonymized?(event), do: forms, else: forms ++ [non_answered_csv(event_id)]
    zip_export(event_id, files)
  end

  # Anonymised responses have no ticket, so no order or ticket type.
  defp order_cells(%Response{ticket: nil}), do: ["", "", "", ""]

  defp order_cells(%Response{ticket: ticket}) do
    [
      ticket.order.id,
      ticket.order.user.full_name,
      ticket.order.user.email,
      ticket.ticket_type.name
    ]
  end

  defp non_answered_csv(event_id) do
    non_answered_query =
      from t in Orders.Ticket,
        join: o in assoc(t, :order),
        join: u in assoc(o, :user),
        join: tt in assoc(t, :ticket_type),
        left_join: fr in assoc(t, :form_response),
        where: o.event_id == ^event_id and is_nil(fr),
        preload: [order: {o, user: u}, ticket_type: tt]

    non_answered_responses =
      Repo.all(non_answered_query)
      |> Enum.map(fn t ->
        [
          t.order.id,
          t.id,
          t.order.user.full_name,
          t.order.user.email,
          t.ticket_type.name
        ]
        |> Enum.map(&csv_cell/1)
      end)

    non_answered =
      [
        [
          "Order id",
          "Ticket id",
          "Order name",
          "Order email",
          "Ticket type"
        ]
        | non_answered_responses
      ]
      |> NimbleCSV.RFC4180.dump_to_iodata()
      |> IO.iodata_to_binary()

    {~c"non-answered.csv", non_answered}
  end

  defp zip_export(event_id, forms) do
    # No spaces or colons, the name ends up in a Content-Disposition header.
    stamp = Calendar.strftime(DateTime.utc_now(), "%Y%m%d-%H%M%S")

    :zip.create(
      # just a name for internal bookkeeping
      ~c"tiki-event-#{event_id}-export-#{stamp}.zip",
      forms,
      [:memory]
    )
  end

  # Prefix cells that a spreadsheet would interpret as a formula.
  @doc false
  def csv_cell(value) when is_binary(value) do
    if String.starts_with?(value, ["=", "+", "-", "@", "\t", "\r"]), do: "'" <> value, else: value
  end

  def csv_cell(nil), do: ""
  def csv_cell(value), do: value

  defp safe_file_name(name), do: String.replace(name, ["/", "\\"], "-")

  defp form_responses_query() do
    from f in Form,
      left_join: fr in assoc(f, :responses),
      left_join: q in assoc(f, :questions),
      order_by: [asc: q.position, asc: q.id],
      preload: [
        responses: fr,
        questions: q
      ]
  end
end
