defmodule Tiki.Forms.Option do
  @moduledoc """
  A selectable option of a `:select` or `:multi_select` question. Options are
  embedded in the question and have a stable id, so answers can refer to an
  option even if its label is renamed.

  Removing a saved option archives it (`archived_at`) instead of deleting it, so
  answers that chose it can still be shown with its label. Archived options are
  hidden in the builder and on the attendee form, and can't be chosen any more.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @derive {Tiki.EventSpec, fields: [:label, :label_sv], skip: [:archived_at]}
  @primary_key {:id, :binary_id, autogenerate: true}
  embedded_schema do
    field :label, :string
    field :label_sv, :string
    # Set by Question.changeset/2 when the option is removed, never cast from params.
    field :archived_at, :utc_datetime
  end

  @doc false
  def changeset(option, attrs) do
    option
    |> cast(attrs, [:label, :label_sv])
    |> validate_required([:label, :label_sv])
  end

  @doc "Whether the option can still be chosen."
  def active?(%__MODULE__{archived_at: archived_at}), do: is_nil(archived_at)
end
