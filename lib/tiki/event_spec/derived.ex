defmodule Tiki.EventSpec.Derived do
  @moduledoc """
  The implementation behind `@derive Tiki.EventSpec`: encodes structs by
  their derive options.
  """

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

  @doc false
  # The schema of a child association or embed.
  def related(module, name) do
    (module.__schema__(:association, name) || module.__schema__(:embed, name)).related
  end
end
