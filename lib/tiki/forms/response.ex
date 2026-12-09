defmodule Tiki.Forms.Response do
  use Tiki.Schema
  import Ecto.Changeset

  alias Tiki.Forms.Answer

  schema "form_responses" do
    field :attendee_name, :string
    field :attendee_email, :string

    belongs_to :form, Tiki.Forms.Form
    belongs_to :ticket, Tiki.Orders.Ticket, type: :binary_id

    embeds_many :answers, Answer, on_replace: :delete

    # Legacy storage, read only by the data migration. Dropped in a later cleanup.
    has_many :question_responses, Tiki.Forms.QuestionResponse

    timestamps()
  end

  @email_format ~r/^[^@\s]+@[^@\s]+$/

  @doc """
  The changeset for a response. `questions_by_id` are the active questions of the
  form the response belongs to. The answers must already be pre-filled with one
  `%Answer{}` per active question (see `Tiki.Forms.change_response/3`).
  """
  def changeset(response, attrs, questions_by_id) do
    response
    |> cast(attrs, [:attendee_name, :attendee_email])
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
    |> unique_constraint(:ticket_id)
  end
end
