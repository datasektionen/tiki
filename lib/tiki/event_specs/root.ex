defmodule Tiki.EventSpecs.Root do
  @moduledoc """
  The top level of an event spec, and the only place that names its
  sections: to the spec what `@derive Tiki.EventSpec` is to each schema.

  A section holds one entry (`:one`), entries by key (`:keyed`) or a list
  (`:list`). A ref points into the keyed section of its related schema, so a
  ticket type's `form` is a key in `forms`.
  """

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
end
