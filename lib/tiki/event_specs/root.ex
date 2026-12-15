defmodule Tiki.EventSpecs.Root do
  @moduledoc """
  The top level of an event spec, and the only place that names its
  sections: to the spec what `@derive Tiki.EventSpec` is to each schema.

  A section holds one entry (`:one`), entries by key (`:keyed`) or a list
  (`:list`). A ref points into the keyed section of its related schema, so a
  ticket type's `form` is a key in `forms`.

  Entries are the objects of a spec with their path, e.g.
  `%{path: "batches[0].ticket_types[1]", parent: "batches[0]", schema: TicketType, key: nil, data: %{...}}`.
  """

  # Messages are returned untranslated; dgettext_noop marks them for extraction.
  use Gettext, backend: TikiWeb.Gettext

  alias Tiki.EventSpec.Derived

  @version 1

  @sections [
    event: %{kind: :one, schema: Tiki.Events.Event, doc: "The event."},
    forms: %{
      kind: :keyed,
      schema: Tiki.Forms.Form,
      doc:
        "Forms by key. Ticket types and the event refer to a form by its key. " <>
          "If left out, the event gets a default form."
    },
    promo_codes: %{
      kind: :keyed,
      schema: Tiki.PromoCodes.PromoCode,
      doc:
        "Promo codes by key. A ticket type lists the keys of the promo codes that " <>
          "unlock it in its `promo_codes`. One code can unlock several ticket types."
    },
    batches: %{
      kind: :list,
      schema: Tiki.Tickets.TicketBatch,
      doc: "Ticket batches. A batch limits how many tickets are sold in it."
    }
  ]

  def version, do: @version

  @doc "`[{name, %{kind, schema, doc}}]`, in spec order."
  def sections, do: @sections

  @doc "Every schema that can appear in a spec."
  def schemas do
    @sections
    |> Enum.map(fn {_name, section} -> section.schema end)
    |> Enum.reduce([], &with_children/2)
    |> Enum.reverse()
  end

  # Depth first, skipping schemas already seen (batches nest batches).
  defp with_children(schema, seen) do
    if schema in seen do
      seen
    else
      Tiki.EventSpec.options(struct(schema)).children
      |> Enum.map(&Derived.related(schema, &1))
      |> Enum.reduce([schema | seen], &with_children/2)
    end
  end

  @doc "The name of the keyed section that refs to `schema` point into."
  def section_for(schema) do
    Enum.find_value(@sections, fn {name, section} ->
      section.kind == :keyed and section.schema == schema and name
    end) || raise ArgumentError, "no keyed section for #{inspect(schema)}"
  end

  ## Encode

  @doc """
  Encodes loaded structs. `loaded` has per section a struct (`:one`),
  `[{struct, key}]` (`:keyed`) or a list of structs (`:list`).
  """
  def encode(loaded) do
    ctx = %{refs: ref_keys(loaded)}

    sections =
      for {name, section} <- @sections,
          do: {name, encode_section(section.kind, Map.fetch!(loaded, name), ctx)}

    Jason.OrderedObject.new([version: @version] ++ sections)
  end

  # {schema, id} -> key, for every struct in a keyed section.
  defp ref_keys(loaded) do
    for {name, %{kind: :keyed, schema: schema}} <- @sections,
        {struct, key} <- Map.fetch!(loaded, name),
        into: %{},
        do: {{schema, struct.id}, key}
  end

  defp encode_section(:one, struct, ctx), do: Tiki.EventSpec.encode(struct, ctx)

  defp encode_section(:keyed, keyed, ctx),
    do:
      Jason.OrderedObject.new(
        for {struct, key} <- keyed, do: {key, Tiki.EventSpec.encode(struct, ctx)}
      )

  defp encode_section(:list, structs, ctx), do: Enum.map(structs, &Tiki.EventSpec.encode(&1, ctx))

  ## Decode

  @doc """
  Checks structure, types and refs. Returns per section a node (`:one`),
  `[{key, node}]` sorted by key (`:keyed`) or a list of nodes (`:list`), see
  `Tiki.EventSpec.Derived.decode/3`.
  """
  def decode(data) when is_map(data) do
    known = ["version" | Enum.map(@sections, fn {name, _} -> to_string(name) end)]

    unknown_errors =
      for key <- Map.keys(data),
          key not in known,
          do: {key, {dgettext_noop("errors", "is not a known field"), []}}

    {decoded, section_errors} =
      Enum.map_reduce(@sections, [], fn {name, section}, errors ->
        path = to_string(name)
        {value, new_errors} = decode_section(section.kind, section.schema, data[path], path)
        {{name, value}, errors ++ new_errors}
      end)

    # Refs are only checked once the structure is valid.
    errors =
      case version_errors(data["version"]) ++ unknown_errors ++ section_errors do
        [] -> ref_errors(data)
        errors -> errors
      end

    if errors == [], do: {:ok, Map.new(decoded)}, else: {:error, errors}
  end

  def decode(_data), do: {:error, [{"", {dgettext_noop("errors", "must be an object"), []}}]}

  defp version_errors(@version), do: []
  defp version_errors(nil), do: [{"version", {dgettext_noop("errors", "is required"), []}}]

  defp version_errors(_),
    do: [{"version", {dgettext_noop("errors", "must be %{version}"), version: @version}}]

  defp decode_section(:one, schema, data, path), do: Derived.decode(schema, data, path)

  defp decode_section(_kind, _schema, nil, _path), do: {[], []}

  defp decode_section(:keyed, schema, map, path) when is_map(map) do
    {nodes, errors} =
      map
      |> Enum.sort_by(&elem(&1, 0))
      |> Enum.map(fn {key, item} ->
        {node, errors} = Derived.decode(schema, item, "#{path}.#{key}")
        {{key, node}, errors}
      end)
      |> Enum.unzip()

    {nodes, List.flatten(errors)}
  end

  defp decode_section(:list, schema, list, path) when is_list(list) do
    {nodes, errors} =
      list
      |> Enum.with_index(fn item, i -> Derived.decode(schema, item, "#{path}[#{i}]") end)
      |> Enum.unzip()

    {nodes, List.flatten(errors)}
  end

  defp decode_section(:keyed, _schema, _value, path),
    do: {[], [{path, {dgettext_noop("errors", "must be an object"), []}}]}

  defp decode_section(:list, _schema, _value, path),
    do: {[], [{path, {dgettext_noop("errors", "must be a list"), []}}]}

  # Every ref names a key in the keyed section of its related schema.
  defp ref_errors(data) do
    keys =
      for {name, %{kind: :keyed}} <- @sections,
          into: %{},
          do: {name, Map.keys(data[to_string(name)] || %{})}

    for %{schema: schema, data: item, path: path} <- entries(data),
        ref <- Tiki.EventSpec.options(struct(schema)).refs,
        section <- [section_for(Derived.related(schema, ref))],
        key <- List.wrap(item[to_string(ref)]),
        key not in keys[section],
        do:
          {"#{path}.#{ref}",
           {dgettext_noop("errors", "%{key} is not in %{section}"), key: key, section: section}}
  end

  ## Entries

  @doc """
  Every entry in raw spec data, in spec order, each followed by its
  children. Parts that aren't objects or lists are skipped.
  """
  def entries(data) do
    {_data, entries} =
      map_reduce_entries(data, [], fn entry, acc -> {entry.data, [entry | acc]} end)

    Enum.reverse(entries)
  end

  @doc """
  Walks the entries like `entries/1`, rebuilding the data:
  `fun.(entry, acc)` returns the entry's new `{data, acc}`, whose children
  are walked next.
  """
  def map_reduce_entries(data, acc, fun) when is_map(data) do
    Enum.reduce(@sections, {data, acc}, fn {name, section}, {data, acc} ->
      path = to_string(name)

      case {section.kind, data[path]} do
        {_kind, nil} ->
          {data, acc}

        {:one, item} ->
          {item, acc} = walk(section.schema, item, path, nil, nil, acc, fun)
          {Map.put(data, path, item), acc}

        {:keyed, map} when is_map(map) ->
          {items, acc} =
            map
            |> Enum.sort()
            |> Enum.map_reduce(acc, fn {key, item}, acc ->
              {item, acc} = walk(section.schema, item, "#{path}.#{key}", key, nil, acc, fun)
              {{key, item}, acc}
            end)

          {Map.put(data, path, Map.new(items)), acc}

        {:list, list} when is_list(list) ->
          {items, acc} = walk_list(section.schema, list, path, nil, acc, fun)
          {Map.put(data, path, items), acc}

        _ ->
          {data, acc}
      end
    end)
  end

  def map_reduce_entries(data, acc, _fun), do: {data, acc}

  defp walk(schema, data, path, key, parent, acc, fun) when is_map(data) do
    {data, acc} = fun.(%{path: path, parent: parent, schema: schema, key: key, data: data}, acc)

    Enum.reduce(Tiki.EventSpec.options(struct(schema)).children, {data, acc}, fn child,
                                                                                 {data, acc} ->
      case data[to_string(child)] do
        items when is_list(items) ->
          related = Derived.related(schema, child)
          {items, acc} = walk_list(related, items, "#{path}.#{child}", path, acc, fun)
          {Map.put(data, to_string(child), items), acc}

        _ ->
          {data, acc}
      end
    end)
  end

  defp walk(_schema, data, _path, _key, _parent, acc, _fun), do: {data, acc}

  defp walk_list(schema, items, path, parent, acc, fun) do
    items
    |> Enum.with_index()
    |> Enum.map_reduce(acc, fn {item, i}, acc ->
      walk(schema, item, "#{path}[#{i}]", nil, parent, acc, fun)
    end)
  end

  @doc """
  The entry that `key` names in ref `ref` of a `schema` entry, or nil.

      iex> ref_entry(spec, TicketType, :form, "default")
      %{path: "forms.default", schema: Form, key: "default", ...}
  """
  def ref_entry(data, schema, ref, key) do
    related = Derived.related(schema, ref)
    section = section_for(related)

    case data[to_string(section)] do
      %{^key => item} ->
        %{path: "#{section}.#{key}", parent: nil, schema: related, key: key, data: item}

      _ ->
        nil
    end
  end
end
