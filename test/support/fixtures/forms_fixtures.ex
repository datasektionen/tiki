defmodule Tiki.FormsFixtures do
  def form_fixture(attrs \\ %{}) do
    event = Tiki.EventsFixtures.event_fixture()

    {:ok, form} =
      attrs
      |> Enum.into(%{
        description: "some description",
        description_sv: "någon beskrivning",
        name: "some name"
      })
      |> then(&Tiki.Forms.create_form(event.id, &1))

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

  @doc "Archives a question without going through the builder."
  def archive_question!(question) do
    question
    |> Ecto.Changeset.change(archived_at: DateTime.utc_now(:second))
    |> Tiki.Repo.update!()
  end
end
