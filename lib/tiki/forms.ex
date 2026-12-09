defmodule Tiki.Forms do
  @moduledoc """
  The Forms context.
  """

  import Ecto.Query, warn: false
  alias Tiki.Orders
  alias Tiki.Repo
  alias Ecto.Multi

  alias Tiki.Forms.Form
  alias Tiki.Forms.QuestionResponse
  alias Tiki.Forms.Response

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
  Creates a form.

  ## Examples

      iex> create_form(%{field: value})
      {:ok, %Form{}}

      iex> create_form(%{field: bad_value})
      {:error, %Ecto.Changeset{}}

  """
  def create_form(event_id, attrs \\ %{}) when is_binary(event_id) do
    %Form{event_id: event_id}
    |> Form.changeset(attrs)
    |> Repo.insert()
  end

  @doc """
  Updates a form.

  ## Examples

      iex> update_form(form, %{field: new_value})
      {:ok, %Form{}}

      iex> update_form(form, %{field: bad_value})
      {:error, %Ecto.Changeset{}}

  """
  def update_form(%Form{} = form, attrs) do
    form
    |> Form.changeset(attrs)
    |> Form.archive_removed_questions()
    |> Repo.update()
  end

  @doc """
  Deletes a form.

  ## Examples

      iex> delete_form(form)
      {:ok, %Form{}}

      iex> delete_form(form)
      {:error, %Ecto.Changeset{}}

  """
  def delete_form(%Form{} = form) do
    Repo.delete(form)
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
  Returns a changeset for a form submission, raises on error
  """
  def get_form_changeset!(form_id, response) do
    {:ok, changeset} = get_form_changeset(form_id, response)
    changeset
  end

  @doc """
  Returns a changeset for a form submission
  """
  def get_form_changeset(form_id, %Response{} = response) do
    attrs =
      response.question_responses
      |> Enum.reduce(%{}, fn qr, acc ->
        Map.put(acc, String.to_atom("#{qr.question_id}"), qr.answer || qr.multi_answer)
      end)

    get_form_changeset(form_id, attrs)
  end

  def get_form_changeset(form_id, attrs) do
    query =
      from f in Form,
        where: f.id == ^form_id,
        left_join: q in assoc(f, :questions),
        on: is_nil(q.archived_at),
        order_by: [asc: q.position, asc: q.id],
        preload: [questions: q]

    case Repo.one(query) do
      nil ->
        {:error, "form not found"}

      form ->
        data = %{}

        types =
          Enum.reduce(form.questions, %{}, fn q, acc ->
            case q.type do
              :multi_select ->
                Map.put(acc, String.to_atom("#{q.id}"), {:array, :string})

              _ ->
                Map.put(acc, String.to_atom("#{q.id}"), :string)
            end
          end)

        changeset =
          {data, types}
          |> Ecto.Changeset.cast(attrs, Map.keys(types))
          |> validate_required(form.questions)
          |> validate_options(form.questions)

        {:ok, changeset}
    end
  end

  defp validate_required(changeset, questions) do
    required =
      Enum.filter(questions, fn %{required: req} -> req end)
      |> Enum.map(fn %{id: id} -> String.to_atom("#{id}") end)

    Ecto.Changeset.validate_required(changeset, required)
  end

  # Temporary: answers are stored as label text until the response rewrite (#45).
  defp option_labels(question) do
    Enum.flat_map(question.options, &[&1.label, &1.label_sv])
  end

  defp validate_options(changeset, questions) do
    Enum.reduce(questions, changeset, fn q, acc ->
      field = String.to_atom("#{q.id}")

      case q.type do
        :select ->
          acc
          |> Ecto.Changeset.validate_change(field, fn field, value ->
            case value in option_labels(q) do
              true -> []
              false -> [{field, "value must be an available option"}]
            end
          end)

        :multi_select ->
          acc
          |> Ecto.Changeset.validate_change(field, fn field, values ->
            labels = option_labels(q)

            case Enum.all?(values, &(&1 in labels)) do
              true -> []
              false -> [{field, "all values must be available options"}]
            end
          end)

        _ ->
          acc
      end
    end)
  end

  @doc """
  Submits a form response for a user and form. Creates a response, as well as
  all the question responses for the form.

  ## Examples

      iex> submit_response(123, %Response{question_responses: [%{question_id: 1, answer: "Answer 1"}]})
      {:ok, %Response{}}

      iex> submit_response(456, %Response{})
      {:error, %Ecto.Changeset{}}

  """
  def submit_response(form_id, ticket_id, attrs) do
    with {:ok, changeset} <- get_form_changeset(form_id, attrs),
         {:ok, data} <- Ecto.Changeset.apply_action(changeset, :create) do
      multi =
        Multi.new()
        |> Multi.one(:form, from(f in Form, where: f.id == ^form_id))
        |> Multi.insert(:response, fn %{form: form} ->
          Response.changeset(%Response{}, %{form_id: form.id, ticket_id: ticket_id})
        end)
        |> Multi.merge(fn %{response: response} ->
          Enum.reduce(data, Multi.new(), fn {key, val}, acc ->
            id = Atom.to_string(key) |> String.to_integer()

            Multi.insert(acc, "question_response_#{key}", fn _ ->
              QuestionResponse.from_answer(response, id, val)
            end)
          end)
        end)
        |> Multi.run(:preloaded_response, fn repo, %{response: response} ->
          {:ok, repo.preload(response, :question_responses)}
        end)

      case Repo.transaction(multi) do
        {:ok, %{preloaded_response: response}} ->
          {:ok, response}
      end
    else
      {:error, reason} ->
        {:error, reason}
    end
  end

  @doc """
  Updates a form response for a form. Modifies the response, as well as
  replaces all the question responses with new answers.

  ## Examples

      iex> update_form_response(123, form_response, %{field: new_value})
      {:ok, %Response{}}

      iex> update_form_response(123, form_response, %{field: bad_value})
      {:error, %Ecto.Changeset{}}

  """
  def update_form_response(form_response, attrs) do
    form_id = form_response.form_id

    with {:ok, changeset} <- get_form_changeset(form_id, attrs),
         {:ok, data} <- Ecto.Changeset.apply_action(changeset, :create) do
      multi =
        Multi.new()
        |> Multi.one(:form, from(f in Form, where: f.id == ^form_id))
        |> Multi.one(:response, from(r in Response, where: r.id == ^form_response.id))
        |> Multi.delete_all(
          :question_responses,
          fn %{response: response} ->
            from(qr in QuestionResponse, where: qr.response_id == ^response.id)
          end
        )
        |> Multi.merge(fn %{response: response} ->
          Enum.reduce(data, Multi.new(), fn {key, val}, acc ->
            id = Atom.to_string(key) |> String.to_integer()

            Multi.insert(acc, "question_response_#{key}", fn _ ->
              QuestionResponse.from_answer(response, id, val)
            end)
          end)
        end)
        |> Multi.run(:preloaded_response, fn repo, %{response: response} ->
          {:ok, repo.preload(response, :question_responses)}
        end)

      case Repo.transaction(multi) do
        {:ok, %{preloaded_response: response}} ->
          {:ok, response}
      end
    else
      {:error, reason} ->
        {:error, reason}
    end
  end

  @doc """
  Returns a list of all rsponses for a form.
  """
  def list_responses!(form_id) do
    form_responses_query()
    |> where([f], f.id == ^form_id)
    |> Repo.one!()
  end

  NimbleCSV.define(CsvParser, separator: ",", escape: "\"")

  @doc """
  Exports all form answers for an event to a zip of csv files. Returns a tuple of
  the file name, and the binary of the zip file.
  """
  def export_event_forms(event_id) do
    # TODO: Refactor this to stream/chunk the results if this is too slow/consumes too much memory

    forms =
      form_responses_query()
      |> where([f], f.event_id == ^event_id)
      |> join(:left, [_, fr], t in assoc(fr, :ticket))
      |> join(:left, [..., t], tt in assoc(t, :ticket_type))
      |> join(:left, [..., t, _], o in assoc(t, :order))
      |> join(:left, [..., o], u in assoc(o, :user))
      |> preload([_, fr, _, _, t, tt, o, u],
        responses: {fr, ticket: {t, ticket_type: tt, order: {o, user: u}}}
      )
      |> Repo.all()
      |> Enum.map(fn form ->
        questions = [
          "Order id",
          "Order name",
          "Order email",
          "Ticket type"
          | Enum.map(form.questions, &Tiki.Forms.Question.display_name/1)
        ]

        responses =
          Enum.map(form.responses, fn response ->
            response_map =
              Enum.reduce(response.question_responses, %{}, fn qr, acc ->
                Map.put(acc, qr.question_id, qr.answer || qr.multi_answer)
              end)

            # Ensure all questions have a response
            [
              response.ticket.order.id,
              response.ticket.order.user.full_name,
              response.ticket.order.user.email,
              response.ticket.ticket_type.name
              | Enum.map(form.questions, fn question ->
                  Map.get(response_map, question.id, "")
                end)
            ]
          end)

        {~c"#{form.name}-responses.csv",
         [questions | responses] |> CsvParser.dump_to_iodata() |> IO.iodata_to_binary()}
      end)

    # Also export all tickets that have not gotten a form response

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
      |> CsvParser.dump_to_iodata()
      |> IO.iodata_to_binary()

    forms = forms ++ [{~c"non-answered.csv", non_answered}]

    :zip.create(
      # just a name for internal bookkeeping
      ~c"tiki-event-#{event_id}-export-#{DateTime.utc_now() |> DateTime.to_string()}.zip",
      forms,
      [:memory]
    )
  end

  @doc """
  The question responses of a response, ordered by the position of their question.

  The questions must be preloaded. Answers to archived questions are left out
  unless `include_archived: true` is passed; use that for admin views.
  """
  def ordered_question_responses(%Response{question_responses: question_responses}, opts \\ []) do
    include_archived? = Keyword.get(opts, :include_archived, false)

    question_responses
    |> Enum.filter(&(include_archived? or is_nil(&1.question.archived_at)))
    |> Enum.sort_by(&{&1.question.position, &1.question.id})
  end

  defp form_responses_query() do
    from f in Form,
      left_join: fr in assoc(f, :responses),
      left_join: qr in assoc(fr, :question_responses),
      left_join: q in assoc(f, :questions),
      order_by: [asc: q.position, asc: q.id],
      preload: [
        responses: {fr, question_responses: qr},
        questions: q
      ]
  end
end
