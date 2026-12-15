defmodule Tiki.Forms.Response do
  use Tiki.Schema
  import Ecto.Changeset
  use Gettext, backend: TikiWeb.Gettext

  alias Tiki.Forms.Answer

  schema "form_responses" do
    field :attendee_name, :string
    field :attendee_email, :string

    field :sensitive_consent_at, :utc_datetime
    field :sensitive_consent, :boolean, virtual: true, default: false

    field :anonymized_at, :utc_datetime

    belongs_to :form, Tiki.Forms.Form
    belongs_to :ticket, Tiki.Orders.Ticket, type: :binary_id

    embeds_many :answers, Answer, on_replace: :delete

    timestamps()
  end

  @email_format ~r/^[^@\s]+@[^@\s]+$/

  @doc """
  The changeset for a response. `questions_by_id` are the active questions of the
  form the response belongs to. The answers must already be pre-filled with one
  `%Answer{}` per active question (see `Tiki.Forms.change_response/3`).
  """
  def changeset(response, attrs, questions_by_id) do
    # The consent checkbox shows the stored consent unless the params say otherwise.
    %{response | sensitive_consent: not is_nil(response.sensitive_consent_at)}
    |> cast(attrs, [:attendee_name, :attendee_email, :sensitive_consent])
    |> update_change(:attendee_name, &String.trim/1)
    |> update_change(:attendee_email, &String.trim/1)
    |> validate_required([:attendee_name, :attendee_email])
    |> validate_format(:attendee_email, @email_format,
      message: Gettext.dgettext(TikiWeb.Gettext, "errors", "has invalid format")
    )
    |> cast_embed(:answers,
      with: &Answer.changeset(&1, &2, questions_by_id),
      required: false
    )
    |> put_sensitive_consent(questions_by_id)
    |> unique_constraint(:ticket_id)
  end

  # Answers to sensitive questions are only stored with consent.
  defp put_sensitive_consent(changeset, questions_by_id) do
    consent? = get_field(changeset, :sensitive_consent)

    cond do
      consent? ->
        put_change(
          changeset,
          :sensitive_consent_at,
          changeset.data.sensitive_consent_at || DateTime.utc_now(:second)
        )

      sensitive_answers?(changeset, questions_by_id) ->
        add_error(
          changeset,
          :sensitive_consent,
          gettext(
            "You have answered a sensitive question, so you need to consent to your answers being stored."
          )
        )

      true ->
        put_change(changeset, :sensitive_consent_at, nil)
    end
  end

  defp sensitive_answers?(changeset, questions_by_id) do
    changeset
    |> get_field(:answers)
    |> Enum.any?(fn answer ->
      answer.values != [] and match?(%{sensitive: true}, questions_by_id[answer.question_id])
    end)
  end
end
