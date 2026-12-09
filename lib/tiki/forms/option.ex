defmodule Tiki.Forms.Option do
  @moduledoc """
  A selectable option of a `:select` or `:multi_select` question. Options are
  embedded in the question and have a stable id, so answers can refer to an
  option even if its label is renamed.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: true}
  embedded_schema do
    field :label, :string
    field :label_sv, :string
  end

  @doc false
  def changeset(option, attrs) do
    option
    |> cast(attrs, [:label, :label_sv])
    |> validate_required([:label, :label_sv])
  end
end
