defmodule Tiki.Forms.Question do
  use Tiki.Schema
  import Ecto.Changeset

  use Gettext, backend: TikiWeb.Gettext

  @derive {
    Tiki.EventSpec,
    fields: [
      :type,
      :name,
      :name_sv,
      :description,
      :description_sv,
      :required,
      :allow_other,
      :sensitive,
      :purpose,
      :purpose_sv
    ],
    children: [:options],
    skip: [:position, :archived_at, :form],
    filter: [options: &Tiki.Forms.Option.active?/1],
    docs: [
      sensitive:
        "Sensitive information, such as health (allergies) or diet. Attendees must consent " <>
          "before answering, the question can't be required and needs a purpose in both " <>
          "languages.",
      purpose: "Why the answer is collected. Required for sensitive questions."
    ]
  }
  schema "form_questions" do
    field :name, :string
    field :name_sv, :string
    field :description, :string
    field :description_sv, :string

    field :required, :boolean, default: false
    # Select and multi select only: also accept one free text answer ("Other").
    field :allow_other, :boolean, default: false

    # Sensitive information: attendees see the purpose and must consent before answering.
    field :sensitive, :boolean, default: false
    field :purpose, :string
    field :purpose_sv, :string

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
      :sensitive,
      :purpose,
      :purpose_sv,
      :form_id
    ])
    |> cast_embed(:options, sort_param: :options_sort, drop_param: :options_drop)
    |> archive_removed_options()
    |> validate_required([:name, :name_sv, :type])
    # Name is a fixed field on the response now. Existing rows keep the type.
    |> validate_exclusion(:type, [:attendee_name])
    |> validate_options_present()
    |> clear_allow_other()
    |> validate_sensitive()
  end

  @doc "The question name, suffixed when the question has been archived."
  def display_name(%__MODULE__{archived_at: nil, name: name}), do: name

  def display_name(%__MODULE__{name: name}),
    do: name <> " " <> gettext("(archived)")

  @doc "The options that can still be chosen (not archived), in order."
  def active_options(%__MODULE__{options: options}),
    do: Enum.filter(options, &Tiki.Forms.Option.active?/1)

  @doc """
  Whether the question is part of an exported event spec: archived questions
  and legacy `:attendee_name` questions (which can't be created any more) are
  left out.
  """
  def exportable?(%__MODULE__{archived_at: archived_at, type: type}),
    do: is_nil(archived_at) and type != :attendee_name

  @doc "Whether the question type has options to choose from."
  def choice?(%__MODULE__{type: type}), do: choice_type?(type)

  @doc false
  def choice_type?(type), do: type in [:select, :multi_select]

  defp clear_allow_other(changeset) do
    if choice_type?(get_field(changeset, :type)),
      do: changeset,
      else: put_change(changeset, :allow_other, false)
  end

  # Saved options that are left out of the params (removed in the builder, or hidden
  # there because they are archived) would be deleted by cast_embed. Archive them
  # instead, so answers that chose them keep their label.
  defp archive_removed_options(changeset) do
    case changeset.changes do
      %{options: options} ->
        now = DateTime.utc_now(:second)

        options =
          Enum.map(options, fn
            %{action: :replace, data: option} = option_changeset ->
              %{option_changeset | action: :update}
              |> put_change(:archived_at, option.archived_at || now)

            option_changeset ->
              option_changeset
          end)

        # Not put_embed/3: Ecto refuses to re-put changesets that were already built.
        %{changeset | changes: %{changeset.changes | options: options}}

      _ ->
        changeset
    end
  end

  # Consent to sensitive answers must be freely given, so the question can't be
  # required, and attendees must be told why the answer is collected.
  defp validate_sensitive(changeset) do
    cond do
      not get_field(changeset, :sensitive) ->
        changeset

      get_field(changeset, :required) ->
        changeset
        |> validate_required([:purpose, :purpose_sv])
        |> add_error(:required, gettext("A sensitive question can't be required"))

      true ->
        validate_required(changeset, [:purpose, :purpose_sv])
    end
  end

  defp validate_options_present(changeset) do
    if choice_type?(get_field(changeset, :type)) and
         not Enum.any?(get_field(changeset, :options), &Tiki.Forms.Option.active?/1) do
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
        purpose: question.purpose_sv,
        options:
          Enum.map(question.options, fn %Tiki.Forms.Option{} = option ->
            %{option | label: option.label_sv}
          end)
    }
  end

  def localize(question, "en"), do: question
end
