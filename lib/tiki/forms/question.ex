defmodule Tiki.Forms.Question do
  use Tiki.Schema
  import Ecto.Changeset

  use Gettext, backend: TikiWeb.Gettext

  schema "form_questions" do
    field :name, :string
    field :name_sv, :string
    field :description, :string
    field :description_sv, :string

    field :required, :boolean, default: false
    # Select and multi select only: also accept one free text answer ("Other").
    field :allow_other, :boolean, default: false

    field :type, Ecto.Enum,
      values: [:text, :text_area, :select, :multi_select, :checkbox, :email, :attendee_name]

    embeds_many :options, Tiki.Forms.Option, on_replace: :delete

    # Set from list order by Form.changeset/2, never cast from params.
    field :position, :integer, default: 0
    field :archived_at, :utc_datetime

    belongs_to :form, Tiki.Forms.Form

    timestamps()
  end

  @doc false
  def changeset(form_question, attrs) do
    form_question
    |> cast(attrs, [
      :name,
      :name_sv,
      :type,
      :description,
      :description_sv,
      :required,
      :allow_other,
      :form_id
    ])
    |> cast_embed(:options, sort_param: :options_sort, drop_param: :options_drop)
    |> validate_required([:name, :name_sv, :type])
    # Name is a fixed field on the response now. Existing rows keep the type.
    |> validate_exclusion(:type, [:attendee_name])
    |> validate_options_present()
    |> clear_allow_other()
  end

  @doc "The question name, suffixed when the question has been archived."
  def display_name(%__MODULE__{archived_at: nil, name: name}), do: name

  def display_name(%__MODULE__{name: name}),
    do: name <> " " <> gettext("(archived)")

  @doc "Whether the question type has options to choose from."
  def choice?(%__MODULE__{type: type}), do: choice_type?(type)

  @doc false
  def choice_type?(type), do: type in [:select, :multi_select]

  defp clear_allow_other(changeset) do
    if choice_type?(get_field(changeset, :type)),
      do: changeset,
      else: put_change(changeset, :allow_other, false)
  end

  defp validate_options_present(changeset) do
    if choice_type?(get_field(changeset, :type)) and
         get_field(changeset, :options) == [] do
      add_error(changeset, :options, gettext("Add at least one option"))
    else
      changeset
    end
  end
end

defimpl Tiki.Localization, for: Tiki.Forms.Question do
  def localize(question, "sv") do
    %Tiki.Forms.Question{
      question
      | name: question.name_sv,
        description: question.description_sv,
        options:
          Enum.map(question.options, fn %Tiki.Forms.Option{} = option ->
            %{option | label: option.label_sv}
          end)
    }
  end

  def localize(question, "en"), do: question
end
