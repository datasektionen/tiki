defmodule Tiki.Forms.Answer do
  @moduledoc """
  An answer to one question, embedded in a `Tiki.Forms.Response`.

  Every answer is a list of strings, whatever the question type:
  text, text area and email hold `["..."]`, a select holds `[option_id]` and a
  multi select holds `[option_id, ...]`.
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
      :error -> add_error(changeset, :values, gettext("unknown question"))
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
    |> validate_length(:values, max: 1)
    |> validate_subset(:values, option_ids(question),
      message: gettext("must be an available option")
    )
  end

  defp validate_type(changeset, %{type: :multi_select} = question) do
    validate_subset(changeset, :values, option_ids(question),
      message: gettext("must be an available option")
    )
  end

  defp validate_type(changeset, %{type: :email}) do
    validate_change(changeset, :values, fn :values, values ->
      if Enum.all?(values, &Regex.match?(@email_format, &1)),
        do: [],
        else: [values: gettext("must be a valid email address")]
    end)
  end

  defp validate_type(changeset, %{type: type}) when type in [:text, :text_area] do
    validate_length(changeset, :values, max: 1)
  end

  defp validate_type(changeset, _question), do: changeset

  defp option_ids(question), do: Enum.map(question.options, & &1.id)
end
