defprotocol Tiki.EventSpec do
  @moduledoc """
  Encodes the schemas that make up an event's setup into spec data.
  See `Tiki.EventSpecs` for the public API.

  Each schema declares what goes into a spec, next to its schema:

      @derive {Tiki.EventSpec,
               fields: [:name, :price],
               refs: [:form],
               children: [:ticket_types],
               skip: [:tickets],
               filter: [ticket_types: &__MODULE__.exportable?/1]}

  * `fields` - plain fields
  * `refs` - `belongs_to` associations, written as the local spec key of the
    struct they point to (looked up in `ctx.refs` by `{schema, id}`), and
    `many_to_many` associations, written as a list of keys. A `many_to_many`
    must be loaded.
  * `children` - `has_many` associations and `embeds_many`, written nested.
    They must be loaded.
  * `skip` - fields and associations that are deliberately not in a spec
  * `filter` - per child, a function that picks which children are written
  * `docs` - per field or ref, a description for people and LLMs writing
    specs (shown in the JSON Schema), for what its type doesn't say
  * `optional` - fields the changeset requires but import fills in itself,
    so a spec can leave them out

  Primary keys, timestamps and `belongs_to` foreign key columns are never
  written and don't need to be declared.
  """

  @impl true
  defmacro __deriving__(module, options) do
    defaults = %{fields: [], refs: [], children: [], skip: [], filter: [], docs: [], optional: []}
    options = Map.merge(defaults, Map.new(options))

    quote do
      defimpl Tiki.EventSpec, for: unquote(module) do
        def encode(struct, ctx),
          do: Tiki.EventSpec.Derived.encode(struct, unquote(Macro.escape(options)), ctx)

        def options(_struct), do: unquote(Macro.escape(options))
      end
    end
  end

  @doc "Encodes a struct, with its children loaded, as a `Jason.OrderedObject`."
  def encode(struct, ctx)

  @doc "The derive options of the struct's schema."
  def options(struct)
end
