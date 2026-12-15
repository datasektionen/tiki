defmodule Tiki.EventSpecTest.IncompleteSchema do
  @moduledoc false
  # Used by Tiki.EventSpecTest to check that the coverage check catches
  # undeclared, unknown and misdeclared fields.
  use Tiki.Schema

  @derive {Tiki.EventSpec,
           fields: [:name, :typo, :parent], filter: [not_a_child: &Function.identity/1]}
  schema "incomplete" do
    field :name, :string
    field :forgotten, :integer
    belongs_to :parent, Tiki.Events.Event, type: :binary_id
  end
end
