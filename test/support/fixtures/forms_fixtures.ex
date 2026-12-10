defmodule Tiki.FormsFixtures do
  @doc """
  A scope for a new user who is an admin of the team that owns the event,
  so it passes `:event_manage` and `:event_view` for that event.
  """
  def manager_scope(%Tiki.Events.Event{team_id: team_id}), do: scope_for_team(team_id)
  def manager_scope(event_id), do: manager_scope(Tiki.Events.get_event!(event_id))

  defp scope_for_team(team_id) do
    user = Tiki.AccountsFixtures.user_fixture()

    %Tiki.Teams.Membership{user_id: user.id, team_id: team_id, role: :admin}
    |> Tiki.Repo.insert!()

    Tiki.Accounts.Scope.for_user(user)
  end

  def form_fixture(attrs \\ %{}) do
    event = Tiki.EventsFixtures.event_fixture()

    {:ok, form} =
      attrs
      |> Enum.into(%{
        description: "some description",
        description_sv: "någon beskrivning",
        name: "some name"
      })
      |> then(&Tiki.Forms.create_form(manager_scope(event), event, &1))

    form
  end

  @doc """
  Params for `Tiki.Forms.change_response/3` as the browser would send them.
  `answers` maps a question id to a string or a list of strings.
  """
  def response_params(answers \\ %{}, extra \\ %{}) do
    Map.merge(
      %{
        "attendee_name" => "Test Attendee",
        "attendee_email" => "attendee@example.com",
        "answers" =>
          answers
          |> Enum.with_index(fn {question_id, value}, index ->
            {"#{index}", %{"question_id" => "#{question_id}", "values" => List.wrap(value)}}
          end)
          |> Map.new()
      },
      extra
    )
  end

  @doc "A saved response on a form with the given questions, all answered with text."
  def response_fixture(attrs \\ %{}) do
    {ticket, form} = ticket_with_form_fixture(get_in(attrs, [:form, :questions]) || [])

    answers = Map.new(form.questions, &{&1.id, "answer #{&1.id}"})
    {:ok, response} = Tiki.Forms.save_response(ticket, response_params(answers))

    response
  end

  @doc """
  A ticket whose ticket type uses a new form with the given questions.
  Returns `{ticket, form}`; `form.questions` are in position order.
  """
  def ticket_with_form_fixture(question_attrs) do
    ticket = Tiki.OrdersFixtures.ticket_fixture() |> Tiki.Repo.preload(:ticket_type)
    form = form_fixture(%{questions: question_attrs})

    ticket.ticket_type
    |> Ecto.Changeset.change(form_id: form.id)
    |> Tiki.Repo.update!()

    {Tiki.Repo.reload!(ticket), Tiki.Forms.get_form!(form.id)}
  end

  @doc """
  A paid order for a buyer named "Buyer Person" with `count` tickets whose
  ticket type uses a new form with the given questions. Returns `{order, form}`.
  """
  def paid_order_fixture(question_attrs, count \\ 1) do
    {ticket, form} = ticket_with_form_fixture(question_attrs)
    ticket = Tiki.Repo.preload(ticket, :order)

    user =
      Tiki.AccountsFixtures.user_fixture()
      |> Ecto.Changeset.change(first_name: "Buyer", last_name: "Person")
      |> Tiki.Repo.update!(returning: [:full_name])

    ticket.order
    |> Ecto.Changeset.change(user_id: user.id, status: :paid)
    |> Tiki.Repo.update!()

    for _ <- 2..count//1 do
      {:ok, _} =
        Tiki.OrdersFixtures.create_ticket(%{
          ticket_type_id: ticket.ticket_type_id,
          order_id: ticket.order_id,
          price: ticket.price
        })
    end

    {Tiki.Orders.get_order!(ticket.order_id), form}
  end

  @doc "Archives a question without going through the builder."
  def archive_question!(question) do
    question
    |> Ecto.Changeset.change(archived_at: DateTime.utc_now(:second))
    |> Tiki.Repo.update!()
  end

  @doc "Archives one option of a question without going through the builder."
  def archive_option!(question, option_id) do
    now = DateTime.utc_now(:second)

    options =
      Enum.map(question.options, fn option ->
        if option.id == option_id,
          do: Ecto.Changeset.change(option, archived_at: now),
          else: Ecto.Changeset.change(option)
      end)

    question
    |> Ecto.Changeset.change()
    |> Ecto.Changeset.put_embed(:options, options)
    |> Tiki.Repo.update!()
  end
end
