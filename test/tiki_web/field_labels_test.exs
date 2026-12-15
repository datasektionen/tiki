defmodule TikiWeb.FieldLabelsTest do
  use ExUnit.Case, async: true

  alias TikiWeb.FieldLabels

  # Options are shown inline in their question, never as a labeled field.
  @unlabeled [{Tiki.Forms.Option, :label}]

  test "every event spec field has a label, so the import preview matches the forms" do
    Gettext.put_locale(TikiWeb.Gettext, "sv")

    # In Swedish, a missing label shows up as the humanized English field name.
    missing =
      for schema <- Tiki.EventSpecs.Root.schemas(),
          options <- [Tiki.EventSpec.options(struct(schema))],
          field <- options.fields ++ options.refs,
          not String.ends_with?(to_string(field), "_sv"),
          {schema, field} not in @unlabeled,
          FieldLabels.label(schema, field) == Phoenix.Naming.humanize(field),
          do: {schema, field}

    assert missing == []
  end
end
