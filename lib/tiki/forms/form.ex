defmodule Tiki.Forms.Form do
  use Tiki.Schema
  import Ecto.Changeset

  @derive {Tiki.EventSpec,
           fields: [:name, :description, :description_sv],
           children: [:questions],
           skip: [:event, :responses, :ticket_types],
           filter: [questions: &Tiki.Forms.Question.exportable?/1]}
  schema "forms" do
    field :name, :string
    field :description, :string
    field :description_sv, :string

    belongs_to :event, Tiki.Events.Event, type: :binary_id

    has_many :questions, Tiki.Forms.Question,
      on_replace: :delete,
      preload_order: [asc: :position, asc: :id]

    has_many :responses, Tiki.Forms.Response
    has_many :ticket_types, Tiki.Tickets.TicketType

    timestamps()
  end

  @doc false
  def changeset(form, attrs) do
    form
    |> cast(attrs, [:name, :description, :description_sv])
    |> validate_required([:name, :description, :event_id])
    |> foreign_key_constraint(:event_id)
    |> cast_assoc(:questions,
      with: &question_changeset/2,
      sort_param: :questions_sort,
      drop_param: :questions_drop
    )
    |> assign_question_positions()
  end

  # Questions removed in the builder are archived instead of deleted, so their
  # answers are kept. Questions that were never saved just disappear.
  def archive_removed_questions(changeset) do
    case changeset.changes do
      %{questions: questions} ->
        now = DateTime.utc_now(:second)

        questions =
          Enum.map(questions, fn
            %{action: :replace, data: %{id: id}} = question when not is_nil(id) ->
              %{question | action: :update} |> change(archived_at: now)

            question ->
              question
          end)

        # Not put_assoc/3: Ecto refuses to re-put changesets that were already built.
        %{changeset | changes: %{changeset.changes | questions: questions}}

      _ ->
        changeset
    end
  end

  # Ecto discards child changesets without changes, which would also discard a
  # reorder-only edit. Forcing a change on `position` keeps them (and their order);
  # the real value is assigned in assign_question_positions/1.
  defp question_changeset(question, attrs) do
    question
    |> Tiki.Forms.Question.changeset(attrs)
    |> force_change(:position, question.position)
  end

  # Positions follow the order of the questions in the changeset. Works on the
  # already-built changes (not put_assoc/3, which refuses :replace changesets).
  defp assign_question_positions(changeset) do
    case changeset.changes do
      %{questions: questions} ->
        {questions, _} =
          Enum.map_reduce(questions, 0, fn
            %{action: action} = question, i when action in [:insert, :update] ->
              {put_change(question, :position, i), i + 1}

            question, i ->
              {question, i}
          end)

        %{changeset | changes: %{changeset.changes | questions: questions}}

      _ ->
        changeset
    end
  end
end

defimpl Tiki.Localization, for: Tiki.Forms.Form do
  def localize(form, "sv") do
    form = %Tiki.Forms.Form{form | description: form.description_sv}

    case form.questions do
      questions when is_list(questions) ->
        %Tiki.Forms.Form{form | questions: Tiki.Localizer.localize(questions)}

      _ ->
        form
    end
  end

  def localize(form, "en"), do: form
end
