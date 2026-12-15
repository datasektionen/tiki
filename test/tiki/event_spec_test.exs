defmodule Tiki.EventSpecTest do
  use ExUnit.Case, async: true

  @schemas Tiki.EventSpecs.Root.schemas()

  # Fields and associations of the schema that are neither declared nor
  # skipped, declared names that don't exist in the schema, and names that
  # are declared as the wrong kind.
  defp coverage(schema) do
    options = Tiki.EventSpec.options(struct(schema))

    foreign_keys =
      for assoc <- schema.__schema__(:associations),
          %Ecto.Association.BelongsTo{owner_key: key} <- [schema.__schema__(:association, assoc)],
          do: key

    implicit =
      schema.__schema__(:primary_key) ++ schema.__schema__(:autogenerate_fields) ++ foreign_keys

    existing = (schema.__schema__(:fields) ++ schema.__schema__(:associations)) -- implicit
    declared = options.fields ++ options.refs ++ options.children ++ options.skip

    # Associations and embeds in `fields` would be written raw, and a filter
    # for something that isn't a child would never be applied.
    nested = schema.__schema__(:associations) ++ schema.__schema__(:embeds)

    misdeclared =
      Enum.filter(options.fields, &(&1 in nested)) ++
        (Keyword.keys(options.filter) -- options.children)

    %{undeclared: existing -- declared, unknown: declared -- existing, misdeclared: misdeclared}
  end

  # When this fails after adding a field to a schema: decide whether the field
  # is part of an event's setup, and add it to `fields` (or `refs`/`children`)
  # or to `skip` in the schema's `@derive Tiki.EventSpec`.
  for schema <- @schemas do
    test "#{inspect(schema)} declares every field and association" do
      assert coverage(unquote(schema)) == %{undeclared: [], unknown: [], misdeclared: []}
    end
  end

  test "every schema deriving Tiki.EventSpec is checked" do
    {:consolidated, impls} = Tiki.EventSpec.__protocol__(:impls)
    assert Enum.sort(impls -- [Tiki.EventSpecTest.IncompleteSchema]) == Enum.sort(@schemas)
  end

  test "the coverage check catches undeclared, unknown and misdeclared fields" do
    assert coverage(Tiki.EventSpecTest.IncompleteSchema) ==
             %{undeclared: [:forgotten], unknown: [:typo], misdeclared: [:parent, :not_a_child]}
  end
end
