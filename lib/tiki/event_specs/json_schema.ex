defmodule Tiki.EventSpecs.JsonSchema do
  @moduledoc """
  The JSON Schema (draft 2020-12) of event specs, for people and LLMs writing
  specs. It is generated, so it can't drift from what import accepts:

  * the top-level sections: `Tiki.EventSpecs.Root`
  * which keys exist, refs and children: the `@derive Tiki.EventSpec` options
  * value types and enum values: the Ecto field types
  * required fields, number limits and excluded enum values: each schema's
    changeset, run on empty params (`changeset.required` and
    `changeset.validations`)
  * defaults: the schema struct's defaults
  * descriptions and fields import fills in: the `docs` and `optional`
    derive options
  """

  alias Tiki.EventSpecs.Root

  @time_description "RFC 3339 time with offset, e.g. 2026-08-28T18:00:00+02:00. " <>
                      "A time without offset is read as Stockholm time."

  @doc "The schema as a map."
  def schema do
    %{
      "$schema" => "https://json-schema.org/draft/2020-12/schema",
      "title" => "Tiki event spec",
      "description" =>
        "The setup of a Tiki event: event details, forms, promo codes, ticket batches, " <>
          "ticket types and releases. Importing a spec always creates a new event.",
      "type" => "object",
      "additionalProperties" => false,
      "required" => [
        "version" | for({name, %{kind: :one}} <- Root.sections(), do: to_string(name))
      ],
      "properties" =>
        Map.new(Root.sections(), fn {name, section} ->
          {to_string(name), section_schema(section)}
        end)
        |> Map.put("version", %{"const" => Root.version()}),
      "$defs" => Map.new(Root.schemas(), &{def_name(&1), definition(&1)})
    }
  end

  defp section_schema(%{kind: :one, schema: schema, doc: doc}),
    do: Map.put(ref(schema), "description", doc)

  defp section_schema(%{kind: :keyed, schema: schema, doc: doc}),
    do: %{"type" => "object", "description" => doc, "additionalProperties" => ref(schema)}

  defp section_schema(%{kind: :list, schema: schema, doc: doc}),
    do: %{"type" => "array", "description" => doc, "items" => ref(schema)}

  defp definition(schema) do
    options = Tiki.EventSpec.options(struct(schema))
    changeset = schema.changeset(struct(schema), %{})
    defaults = struct(schema)

    # A required field with a default, or one import fills in, can be left out.
    required =
      for f <- options.fields,
          f in changeset.required,
          Map.get(defaults, f) == nil,
          f not in options.optional,
          do: f

    fields =
      for field <- options.fields do
        {field, field_schema(schema, field, changeset, defaults, field in required)}
      end

    refs = for ref <- options.refs, do: {ref, ref_schema(schema, ref)}

    # The derive `docs` override the generated descriptions.
    describe = fn {key, value} ->
      case options.docs[key] do
        nil -> {key, value}
        doc -> {key, Map.put(value, "description", doc)}
      end
    end

    children =
      for child <- options.children do
        {child,
         %{"type" => "array", "items" => ref(Tiki.EventSpec.Derived.related(schema, child))}}
      end

    %{
      "type" => "object",
      "additionalProperties" => false,
      "required" => Enum.map(required, &to_string/1),
      "properties" =>
        Map.new(fields ++ refs ++ children, fn field ->
          {key, value} = describe.(field)
          {to_string(key), value}
        end)
    }
  end

  defp ref_schema(schema, ref) do
    case schema.__schema__(:association, ref) do
      %Ecto.Association.BelongsTo{related: related} ->
        %{
          "type" => ["string", "null"],
          "description" => "The key of an entry in `#{Root.section_for(related)}`."
        }

      %Ecto.Association.ManyToMany{related: related} ->
        %{
          "type" => "array",
          "items" => %{"type" => "string"},
          "description" => "The keys of entries in `#{Root.section_for(related)}`."
        }
    end
  end

  defp field_schema(schema, field, changeset, defaults, required?) do
    type_schema(schema, field)
    |> add_validations(Keyword.get_values(changeset.validations, field))
    |> add_default(Map.get(defaults, field))
    |> nullable(not required?)
  end

  defp type_schema(schema, field) do
    case schema.__schema__(:type, field) do
      :string ->
        %{"type" => "string"}

      :integer ->
        %{"type" => "integer"}

      :boolean ->
        %{"type" => "boolean"}

      Tiki.Types.DatetimeStockholm ->
        %{"type" => "string", "description" => @time_description}

      {:parameterized, {Ecto.Enum, _}} ->
        %{"enum" => Ecto.Enum.dump_values(schema, field)}
    end
  end

  defp add_validations(field_schema, validations) do
    Enum.reduce(validations, field_schema, fn
      {:number, opts}, acc ->
        Map.merge(acc, Map.new(opts, &number_limit/1))

      {:exclusion, values}, acc ->
        Map.update!(acc, "enum", &(&1 -- Enum.map(values, fn v -> to_string(v) end)))

      _, acc ->
        acc
    end)
  end

  defp number_limit({:greater_than_or_equal_to, n}), do: {"minimum", n}
  defp number_limit({:greater_than, n}), do: {"exclusiveMinimum", n}
  defp number_limit({:less_than_or_equal_to, n}), do: {"maximum", n}
  defp number_limit({:less_than, n}), do: {"exclusiveMaximum", n}

  defp add_default(field_schema, nil), do: field_schema
  defp add_default(field_schema, default), do: Map.put(field_schema, "default", default)

  defp nullable(field_schema, false), do: field_schema

  defp nullable(%{"type" => type} = field_schema, true),
    do: %{field_schema | "type" => [type, "null"]}

  defp nullable(%{"enum" => values} = field_schema, true),
    do: %{field_schema | "enum" => values ++ [nil]}

  defp ref(schema), do: %{"$ref" => "#/$defs/#{def_name(schema)}"}

  defp def_name(schema), do: schema |> Module.split() |> List.last() |> Macro.underscore()
end
