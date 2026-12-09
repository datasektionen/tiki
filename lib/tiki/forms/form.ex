defmodule Tiki.Forms.Form do
  use Tiki.Schema
  import Ecto.Changeset

  schema "forms" do
    field :name, :string
    field :description, :string
    field :description_sv, :string

    belongs_to :event, Tiki.Events.Event, type: :binary_id

    has_many :questions, Tiki.Forms.Question,
      on_replace: :delete,
      preload_order: [asc: :position, asc: :id]

    has_many :responses, Tiki.Forms.Response, on_replace: :delete
    has_many :ticket_types, Tiki.Tickets.TicketType, on_replace: :delete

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

  # Ecto discards child changesets without changes, which would also discard a
  # reorder-only edit. Forcing a change on `position` keeps them (and their order);
  # the real value is assigned in assign_question_positions/1.
  defp question_changeset(question, attrs) do
    question
    |> Tiki.Forms.Question.changeset(attrs)
    |> force_change(:position, question.position)
  end

  # Positions follow the order of the questions in the changeset.
  defp assign_question_positions(changeset) do
    case Map.has_key?(changeset.changes, :questions) &&
           get_assoc(changeset, :questions, :changeset) do
      falsy when falsy in [false, []] ->
        changeset

      questions ->
        {kept, removed} = Enum.split_with(questions, &(&1.action in [:insert, :update]))

        kept =
          kept
          |> Enum.with_index()
          |> Enum.map(fn {question, i} -> put_change(question, :position, i) end)

        put_assoc(changeset, :questions, kept ++ removed)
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
