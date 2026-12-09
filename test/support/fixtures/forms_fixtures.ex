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

  def response_fixture(attrs \\ %{}) do
    form = form_fixture(Map.get(attrs, :form, %{}))
    ticket = Tiki.OrdersFixtures.ticket_fixture()

    question_ids = Tiki.Forms.get_form!(form.id).questions |> Enum.map(& &1.id)

    response = %Tiki.Forms.Response{
      question_responses:
        Enum.map(question_ids, fn id ->
          %{question_id: id, answer: "answer #{id}"}
        end)
    }

    {:ok, response} = Tiki.Forms.submit_response(form.id, ticket.id, response)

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

    {ticket, Tiki.Forms.get_form!(form.id)}
  end

  @doc "Archives a question without going through the builder."
  def archive_question!(question) do
    question
    |> Ecto.Changeset.change(archived_at: DateTime.utc_now(:second))
    |> Tiki.Repo.update!()
  end
end
