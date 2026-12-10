defmodule Tiki.Forms.Answer do
  @moduledoc """
  An answer to one question, embedded in a `Tiki.Forms.Response`.

  Every answer is a list of strings, whatever the question type:
  text, text area and email hold `["..."]`, a select holds `[option_id]` and a
  multi select holds `[option_id, ...]`. A checkbox holds `["true"]` when ticked
  and `[]` otherwise, so a required checkbox must be ticked.

  A select or multi select question with `allow_other` also accepts one value that
  is not an option id: the free text the attendee wrote under "Other".
  """
  use Ecto.Schema
  import Ecto.Changeset

  use Gettext, backend: TikiWeb.Gettext

  @primary_key {:question_id, :id, autogenerate: false}
  embedded_schema do
    field :values, {:array, :string}, default: []
  end

  @email_format ~r/^[^@\s]+@[^@\s]+$/

  @doc """
  Casts and validates an answer against its question. `questions_by_id` are the
  active questions of the form; `question_id` is never cast from params.
  """
  def changeset(answer, params, questions_by_id) do
    changeset = cast(answer, params, [:values]) |> update_change(:values, &clean/1)

    case Map.fetch(questions_by_id, answer.question_id) do
      {:ok, question} -> validate_for(changeset, question)
      :error -> add_error(changeset, :values, gettext("Unknown question"))
    end
  end

  defp clean(values) do
    values |> Enum.map(&String.trim/1) |> Enum.reject(&(&1 == ""))
  end

  defp validate_for(changeset, question) do
    changeset
    |> validate_required_values(question)
    |> validate_type(question)
  end

  defp validate_required_values(changeset, %{required: true}) do
    if get_field(changeset, :values) == [] do
      add_error(changeset, :values, Gettext.dgettext(TikiWeb.Gettext, "errors", "can't be blank"))
    else
      changeset
    end
  end

  defp validate_required_values(changeset, _), do: changeset

  defp validate_type(changeset, %{type: :select} = question) do
    changeset
    |> validate_length(:values,
      max: 1,
      message:
        if(question.allow_other,
          do: gettext("Choose an option or fill in Other, not both"),
          else: gettext("Choose only one option")
        )
    )
    |> validate_options(question)
  end

  defp validate_type(changeset, %{type: :multi_select} = question) do
    validate_options(changeset, question)
  end

  defp validate_type(changeset, %{type: :checkbox}) do
    validate_subset(changeset, :values, ["true"], message: "is invalid")
  end

  defp validate_type(changeset, %{type: :email}) do
    validate_change(changeset, :values, fn :values, values ->
      if Enum.all?(values, &Regex.match?(@email_format, &1)),
        do: [],
        else: [values: gettext("Must be a valid email address")]
    end)
  end

  defp validate_type(changeset, %{type: type}) when type in [:text, :text_area] do
    validate_length(changeset, :values, max: 1)
  end

  defp validate_type(changeset, _question), do: changeset

  defp validate_options(changeset, %{allow_other: true} = question) do
    validate_change(changeset, :values, fn :values, values ->
      if length(values -- option_ids(question)) > 1,
        do: [values: gettext("Only one Other answer is allowed")],
        else: []
    end)
  end

  defp validate_options(changeset, question) do
    validate_subset(changeset, :values, option_ids(question),
      message: gettext("Must be an available option")
    )
  end

  # Archived options can't be chosen any more.
  defp option_ids(question),
    do: question |> Tiki.Forms.Question.active_options() |> Enum.map(& &1.id)
end
