defmodule Tiki.EventSpec.Derived do
  @moduledoc """
  The implementation behind `@derive Tiki.EventSpec`: encodes structs and
  decodes spec data by their derive options.
  """

  # Messages are returned untranslated; dgettext_noop marks them for extraction.
  use Gettext, backend: TikiWeb.Gettext

  @doc false
  def encode(struct, options, ctx) do
    fields = for field <- options.fields, do: {field, encode_value(Map.fetch!(struct, field))}
    refs = for assoc <- options.refs, do: {assoc, encode_ref(struct, assoc, ctx)}

    children =
      for child <- options.children, do: {child, encode_children(struct, child, options, ctx)}

    Jason.OrderedObject.new(fields ++ refs ++ children)
  end

  # Times are written as RFC 3339 with the Stockholm offset.
  defp encode_value(%DateTime{} = dt),
    do: dt |> DateTime.shift_zone!("Europe/Stockholm") |> DateTime.to_iso8601()

  defp encode_value(value), do: value

  # A belongs_to is written as the local spec key of the struct it points to,
  # a many_to_many as the sorted keys of the structs it points to. A struct
  # outside the spec (e.g. another event's form) has no key and is left out,
  # so import falls back to the default.
  defp encode_ref(%module{} = struct, assoc, ctx) do
    case module.__schema__(:association, assoc) do
      %Ecto.Association.BelongsTo{owner_key: owner_key, related: related} ->
        case Map.fetch!(struct, owner_key) do
          nil -> nil
          id -> Map.get(ctx.refs, {related, id})
        end

      %Ecto.Association.ManyToMany{related: related} ->
        struct
        |> Map.fetch!(assoc)
        |> Enum.flat_map(&List.wrap(Map.get(ctx.refs, {related, &1.id})))
        |> Enum.sort()
    end
  end

  defp encode_children(struct, child, options, ctx) do
    keep? = Keyword.get(options.filter, child, fn _ -> true end)
    for child <- Map.fetch!(struct, child), keep?.(child), do: Tiki.EventSpec.encode(child, ctx)
  end

  @doc """
  Decodes the spec data of one schema, with its children, into a node:

      %{path: "batches[0]", attrs: %{name: "Groups", max_size: 144},
        refs: %{form: "default"}, children: %{sub_batches: [node]}}

  Only checks structure and types. The changesets validate the rest when
  the node is written, and report errors at its `path`.

  Returns `{node, errors}`.
  """
  def decode(module, data, path) when is_map(data) do
    options = Tiki.EventSpec.options(struct(module))
    known = Enum.map(options.fields ++ options.refs ++ options.children, &Atom.to_string/1)

    unknown_errors =
      for key <- Map.keys(data),
          key not in known,
          do: {join(path, key), {dgettext_noop("errors", "is not a known field"), []}}

    {attrs, field_errors} = decode_fields(module, data, options.fields, path)
    {refs, ref_errors} = decode_refs(module, data, options.refs, path)
    {children, child_errors} = decode_children(module, data, options.children, path)

    {%{path: path, attrs: attrs, refs: refs, children: children},
     unknown_errors ++ field_errors ++ ref_errors ++ child_errors}
  end

  def decode(_module, nil, path),
    do: {nil, [{path, {dgettext_noop("errors", "is required"), []}}]}

  def decode(_module, _data, path),
    do: {nil, [{path, {dgettext_noop("errors", "must be an object"), []}}]}

  # Casts with the schema's own Ecto types, e.g. Tiki.Types.DatetimeStockholm.
  defp decode_fields(module, data, fields, path) do
    types = Map.new(fields, &{&1, module.__schema__(:type, &1)})
    changeset = Ecto.Changeset.cast({%{}, types}, data, fields)

    errors = for {field, error} <- changeset.errors, do: {join(path, field), error}
    {changeset.changes, errors}
  end

  defp decode_refs(module, data, refs, path) do
    Enum.reduce(refs, {%{}, []}, fn ref, {refs, errors} ->
      many? = match?(%Ecto.Association.ManyToMany{}, module.__schema__(:association, ref))

      value = Map.get(data, Atom.to_string(ref))

      cond do
        value == nil ->
          {refs, errors}

        not many? and is_binary(value) ->
          {Map.put(refs, ref, value), errors}

        many? and is_list(value) and Enum.all?(value, &is_binary/1) ->
          {Map.put(refs, ref, Enum.uniq(value)), errors}

        many? ->
          {refs,
           [
             {join(path, ref), {dgettext_noop("errors", "must be a list of strings"), []}}
             | errors
           ]}

        true ->
          {refs, [{join(path, ref), {dgettext_noop("errors", "must be a string"), []}} | errors]}
      end
    end)
  end

  defp decode_children(module, data, children, path) do
    Enum.reduce(children, {%{}, []}, fn child, {decoded, errors} ->
      child_path = join(path, child)

      case Map.get(data, Atom.to_string(child)) do
        nil ->
          {Map.put(decoded, child, []), errors}

        list when is_list(list) ->
          {nodes, child_errors} =
            list
            |> Enum.with_index(fn item, i ->
              decode(related(module, child), item, "#{child_path}[#{i}]")
            end)
            |> Enum.unzip()

          {Map.put(decoded, child, nodes), errors ++ List.flatten(child_errors)}

        _ ->
          {decoded, errors ++ [{child_path, {dgettext_noop("errors", "must be a list"), []}}]}
      end
    end)
  end

  @doc false
  # The schema of a child association or embed.
  def related(module, name) do
    (module.__schema__(:association, name) || module.__schema__(:embed, name)).related
  end

  defp join("", key), do: to_string(key)
  defp join(path, key), do: "#{path}.#{key}"
end
