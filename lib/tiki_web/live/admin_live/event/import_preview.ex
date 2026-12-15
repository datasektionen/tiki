defmodule TikiWeb.AdminLive.Event.ImportPreview do
  @moduledoc """
  The preview on the import page: an overview of the event, the ticket tree,
  forms and promo codes, and a sheet with every field of an item.

  Items are `Tiki.EventSpecs.Root` entries, identified by the same spec paths
  that errors and warnings use, and fields follow each schema's derive
  options, so only the layout here knows the shape of a spec.
  """

  use TikiWeb, :html

  import TikiWeb.Component.Badge
  import TikiWeb.Component.Sheet
  import TikiWeb.Component.Tooltip, only: [hint: 1]

  alias Tiki.EventSpecs.Root
  alias Tiki.Events.Event
  alias Tiki.Forms.Form
  alias Tiki.Forms.Question
  alias Tiki.PromoCodes.PromoCode
  alias Tiki.Releases.Release
  alias Tiki.Tickets.TicketBatch
  alias Tiki.Tickets.TicketType
  alias Tiki.Types.DatetimeStockholm
  alias TikiWeb.FieldLabels

  # The schemas whose entries can be opened in the sheet.
  @kinds %{
    Event => :event,
    Form => :form,
    TicketBatch => :batch,
    TicketType => :ticket_type,
    Release => :release
  }

  # Shown in the sheet header instead of in the field list.
  @title_fields [:name, :name_sv]

  attr :preview, :map, required: true
  attr :selected, :string, default: nil

  def preview(assigns) do
    spec = assigns.preview.spec
    entries = Root.entries(spec)

    # The entries that can be opened, with their kind.
    items =
      for entry <- entries,
          kind <- [@kinds[entry.schema]],
          kind != nil,
          do: Map.put(entry, :kind, kind)

    event = Enum.find(items, &(&1.kind == :event))
    children = Enum.group_by(items, & &1.parent)
    default_form = event.data["default_form"]

    assigns =
      assign(assigns,
        event: event,
        batches: of_kind(children[nil], :batch),
        # The default form first.
        forms: items |> of_kind(:form) |> Enum.sort_by(&{&1.key != default_form, &1.key}),
        promo_codes: Enum.filter(entries, &(&1.schema == PromoCode)),
        item: Enum.find(items, &(&1.path == assigns.selected)),
        ctx: %{
          spec: spec,
          items: items,
          children: children,
          default_form: default_form,
          warnings:
            Map.new(assigns.preview.warnings, fn {path, w} -> {path, translate_error(w)} end)
        }
      )

    ~H"""
    <div id="import-preview" class="flex flex-col gap-10">
      <.warnings :if={@preview.warnings != []} warnings={@preview.warnings} ctx={@ctx} />
      <.event_card event={@event} summary={@preview.summary} ctx={@ctx} />
      <.tickets batches={@batches} ctx={@ctx} />
      <.forms :if={@forms != []} forms={@forms} ctx={@ctx} />
      <.promo_codes :if={@promo_codes != []} promo_codes={@promo_codes} />

      <div class="flex items-center gap-4 border-t pt-6">
        <.button id="create-button" phx-click="create" phx-disable-with={gettext("Creating...")}>
          {gettext("Create event")}
        </.button>
        <p class="text-muted-foreground text-sm">{gettext("The event is created hidden.")}</p>
      </div>
    </div>

    <.sheet :if={@item}>
      <.sheet_content
        show
        id="import-detail"
        side="right"
        class="w-full"
        on_cancel={JS.push("select", value: %{path: nil})}
      >
        <.detail item={@item} ctx={@ctx} />
      </.sheet_content>
    </.sheet>
    """
  end

  attr :warnings, :list, required: true
  attr :ctx, :map, required: true

  defp warnings(assigns) do
    ~H"""
    <div
      id="import-warnings"
      class="border-warning/50 bg-warning-background text-warning-foreground rounded-lg border p-4 text-sm"
    >
      <p class="flex items-center gap-2 font-medium">
        <.icon name="hero-exclamation-triangle" class="size-4" />
        {gettext("Check these times")}
      </p>
      <ul class="mt-2 flex flex-col gap-1 pl-6">
        <li :for={{path, message} <- @warnings}>
          <button
            type="button"
            class="font-mono text-xs underline"
            phx-click="select"
            phx-value-path={item_path(path, @ctx.items)}
          >
            {path}
          </button>
          <span class="ml-1">{translate_error(message)}</span>
        </li>
      </ul>
    </div>
    """
  end

  attr :event, :map, required: true
  attr :summary, :map, required: true
  attr :ctx, :map, required: true

  defp event_card(assigns) do
    assigns = assign(assigns, data: assigns.event.data)

    ~H"""
    <section class="bg-card rounded-xl border p-6">
      <div class="flex items-start justify-between gap-4">
        <div class="min-w-0">
          <h2 class="text-2xl font-semibold tracking-tight">
            {translation(@data, "name", :primary)}
          </h2>
          <p :if={translation(@data, "name", :secondary)} class="text-muted-foreground mt-1">
            {translation(@data, "name", :secondary)}
          </p>
        </div>
        <.button
          id={"item-#{dom_id(@event.path)}"}
          variant="outline"
          phx-click="select"
          phx-value-path={@event.path}
          class="shrink-0"
        >
          {gettext("Details")}
          <.warning_dot :if={has_warning?(@event.path, @ctx)} class="ml-2" />
        </.button>
      </div>

      <div class="text-muted-foreground mt-4 flex flex-wrap gap-x-6 gap-y-2 text-sm">
        <span class="inline-flex items-center gap-1.5">
          <.icon name="hero-calendar" class="size-4" />
          {format_time(@data["start_time"])}
          <span :if={@data["end_time"]}>– {format_time(@data["end_time"])}</span>
        </span>
        <span :if={@data["location"]} class="inline-flex items-center gap-1.5">
          <.icon name="hero-map-pin" class="size-4" />
          {@data["location"]}
        </span>
      </div>

      <div class="mt-6 flex flex-wrap gap-2">
        <.stat :for={{count, label} <- stats(@summary)} count={count} label={label} />
      </div>
    </section>
    """
  end

  defp stats(summary) do
    for {schema, label} <- [
          {TicketBatch, gettext("batches")},
          {TicketType, gettext("ticket types")},
          {Release, gettext("releases")},
          {Form, gettext("forms")},
          {PromoCode, gettext("promo codes")}
        ],
        do: {Map.get(summary, schema, 0), label}
  end

  attr :batches, :list, required: true
  attr :ctx, :map, required: true

  defp tickets(assigns) do
    ~H"""
    <section>
      <.section_header
        title={gettext("Tickets")}
        subtitle={gettext("Click a batch, ticket type or release to see all its details.")}
      />
      <p :if={@batches == []} class="text-muted-foreground text-sm">{gettext("No batches")}</p>
      <div class="flex flex-col gap-4">
        <.batch :for={batch <- @batches} batch={batch} ctx={@ctx} />
      </div>
    </section>
    """
  end

  attr :forms, :list, required: true
  attr :ctx, :map, required: true

  defp forms(assigns) do
    ~H"""
    <section>
      <.section_header title={gettext("Forms")} />
      <div class="divide-y rounded-lg border">
        <.row :for={form <- @forms} path={form.path} icon={kind_icon(:form)} ctx={@ctx}>
          <span class="font-medium">{title(form)}</span>
          <.hint :if={form.key == @ctx.default_form} text={FieldLabels.label(Event, :default_form)}>
            <.badge variant="secondary">{gettext("Default")}</.badge>
          </.hint>
          <:aside>
            {ngettext("1 question", "%{count} questions", length(form.data["questions"] || []))}
          </:aside>
        </.row>
      </div>
    </section>
    """
  end

  attr :promo_codes, :list, required: true

  defp promo_codes(assigns) do
    ~H"""
    <section>
      <.section_header
        title={gettext("Promo codes")}
        subtitle={gettext("Hand these out to unlock the ticket types that require a code.")}
      />
      <.promo_code_list id="import-promo-codes" promo_codes={@promo_codes} />
    </section>
    """
  end

  attr :promo_codes, :list, required: true
  attr :id, :string, default: nil

  defp promo_code_list(assigns) do
    ~H"""
    <ul id={@id} class="divide-y rounded-lg border text-sm">
      <li :for={pc <- @promo_codes} class="flex items-center justify-between gap-4 px-4 py-3">
        <span>{title(pc)}</span>
        <.code_chip code={pc.data["code"]} />
      </li>
    </ul>
    """
  end

  attr :count, :integer, required: true
  attr :label, :string, required: true

  defp stat(assigns) do
    ~H"""
    <span class="bg-muted inline-flex items-baseline gap-1 rounded-md px-3 py-1.5 text-sm">
      <span class="font-semibold tabular-nums">{@count}</span>
      <span class="text-muted-foreground">{@label}</span>
    </span>
    """
  end

  attr :title, :string, required: true
  attr :subtitle, :string, default: nil

  defp section_header(assigns) do
    ~H"""
    <div class="mb-4">
      <h2 class="text-lg font-semibold">{@title}</h2>
      <p :if={@subtitle} class="text-muted-foreground text-sm">{@subtitle}</p>
    </div>
    """
  end

  attr :batch, :map, required: true, doc: "a batch item"
  attr :ctx, :map, required: true

  defp batch(assigns) do
    children = assigns.ctx.children[assigns.batch.path] || []

    assigns =
      assign(assigns,
        data: assigns.batch.data,
        items: of_kind(children, :ticket_type) ++ of_kind(children, :release),
        sub_batches: of_kind(children, :batch)
      )

    ~H"""
    <div class="bg-muted/40 rounded-lg border">
      <.row path={@batch.path} icon={kind_icon(:batch)} ctx={@ctx} class="rounded-t-lg">
        <span class="font-semibold">{translation(@data, "name", :primary)}</span>
        <:aside :if={@data["max_size"]}>
          {gettext("max %{size}", size: @data["max_size"])}
        </:aside>
      </.row>

      <div class="flex flex-col gap-2 px-3 pb-3">
        <div :if={@items != []} class="bg-background divide-y rounded-md border">
          <.batch_item :for={item <- @items} item={item} ctx={@ctx} />
        </div>

        <.batch :for={sub <- @sub_batches} batch={sub} ctx={@ctx} />
      </div>
    </div>
    """
  end

  attr :item, :map, required: true
  attr :ctx, :map, required: true

  defp batch_item(%{item: %{kind: :ticket_type}} = assigns) do
    assigns = assign(assigns, data: assigns.item.data)

    ~H"""
    <.row path={@item.path} icon={kind_icon(:ticket_type)} ctx={@ctx}>
      <span class="truncate">{translation(@data, "name", :primary)}</span>
      <.hint
        :if={@data["restricted"]}
        text={FieldLabels.label(TicketType, :restricted)}
      >
        <.icon name="hero-lock-closed" class="text-muted-foreground size-3.5 shrink-0" />
      </.hint>
      <:aside>
        <.hint
          :for={pc <- refs(@ctx, @item, :promo_codes)}
          align="end"
          text={FieldLabels.label(TicketType, :promo_codes)}
        >
          <.code_chip code={pc.data["code"]} />
        </.hint>
        <.hint
          :for={form <- refs(@ctx, @item, :form)}
          :if={form.key != @ctx.default_form}
          align="end"
          text={FieldLabels.label(TicketType, :form)}
        >
          <.badge variant="outline" class="gap-1">
            <.icon name={kind_icon(:form)} class="size-3" />
            {title(form)}
          </.badge>
        </.hint>
        <span class="text-foreground w-20 text-right font-medium tabular-nums">
          {@data["price"]} kr
        </span>
      </:aside>
    </.row>
    """
  end

  defp batch_item(%{item: %{kind: :release}} = assigns) do
    ~H"""
    <.row path={@item.path} icon={kind_icon(:release)} ctx={@ctx}>
      <span class="truncate">{translation(@item.data, "name", :primary)}</span>
      <:aside>
        {gettext("opens %{time}", time: format_time(@item.data["opens_at"]))}
      </:aside>
    </.row>
    """
  end

  attr :path, :string, required: true
  attr :icon, :string, required: true
  attr :ctx, :map, required: true
  attr :class, :string, default: nil
  slot :inner_block, required: true
  slot :aside

  # A clickable row that opens the item's details.
  defp row(assigns) do
    ~H"""
    <button
      type="button"
      id={"item-#{dom_id(@path)}"}
      phx-click="select"
      phx-value-path={@path}
      class={[
        "flex w-full items-center gap-3 px-4 py-3 text-left text-sm transition-colors hover:bg-accent",
        @class
      ]}
    >
      <.icon name={@icon} class="text-muted-foreground size-4 shrink-0" />
      <span class="flex min-w-0 items-center gap-2">{render_slot(@inner_block)}</span>
      <.warning_dot :if={has_warning?(@path, @ctx)} />
      <span class="text-muted-foreground ml-auto flex shrink-0 items-center gap-2">
        {render_slot(@aside)}
      </span>
    </button>
    """
  end

  attr :code, :string, required: true

  defp code_chip(assigns) do
    ~H|<code class="bg-muted font-mono rounded px-1.5 py-0.5 text-xs">{@code}</code>|
  end

  attr :class, :string, default: nil

  defp warning_dot(assigns) do
    ~H"""
    <span
      class={["size-2 bg-warning inline-block shrink-0 rounded-full", @class]}
      title={gettext("Has warnings")}
    />
    """
  end

  attr :item, :map, required: true
  attr :ctx, :map, required: true

  defp detail(assigns) do
    ~H"""
    <div class="flex flex-col gap-4 pr-6">
      <div class="border-b pb-4">
        <p class="text-muted-foreground flex items-center gap-1.5 text-xs font-medium tracking-wide">
          <.icon name={kind_icon(@item.kind)} class="size-3.5" />
          {kind_label(@item.kind)}
        </p>
        <h2 class="mt-3 text-xl font-semibold">{title(@item)}</h2>
        <p :if={translation(@item.data, "name", :secondary)} class="text-muted-foreground">
          {translation(@item.data, "name", :secondary)}
        </p>
      </div>

      <.fields item={@item} ctx={@ctx} />
      <.extra item={@item} ctx={@ctx} />
    </div>
    """
  end

  attr :item, :map, required: true
  attr :ctx, :map, required: true

  # Long texts stacked (English, then Swedish), then every other field in
  # derive order as labeled rows, with its Swedish twin below it.
  defp fields(assigns) do
    options = Tiki.EventSpec.options(struct(assigns.item.schema))
    keys = (options.fields ++ options.refs) -- @title_fields

    {texts, rows} =
      keys
      |> Enum.reject(&sv_twin?(&1, keys))
      |> Enum.split_with(&(&1 == :description))

    assigns = assign(assigns, texts: texts, rows: rows, keys: keys, refs: options.refs)

    ~H"""
    <.detail_section :for={key <- @texts} title={FieldLabels.label(@item.schema, key)}>
      <.text_block
        :for={{suffix, label} <- languages()}
        label={label}
        text={@item.data["#{key}#{suffix}"]}
      />
    </.detail_section>

    <.detail_section :if={@rows != []} title={gettext("Settings")}>
      <dl class="divide-y border-t text-sm last:border-b">
        <div :for={key <- @rows} class="grid grid-cols-5 gap-4 py-3">
          <dt class="text-muted-foreground col-span-2">{FieldLabels.label(@item.schema, key)}</dt>
          <dd class="col-span-3 min-w-0">
            <div
              :for={{k, i} <- Enum.with_index(row_keys(key, @keys))}
              class={i > 0 && "text-muted-foreground mt-0.5"}
            >
              <.value
                field={key}
                value={@item.data[to_string(k)]}
                ref?={key in @refs}
                item={@item}
                ctx={@ctx}
              />
            </div>
            <p
              :if={@ctx.warnings["#{@item.path}.#{key}"]}
              class="text-warning mt-1 flex items-start gap-1 text-xs"
            >
              <.icon name="hero-exclamation-triangle" class="size-3.5 mt-px shrink-0" />
              {@ctx.warnings["#{@item.path}.#{key}"]}
            </p>
          </dd>
        </div>
      </dl>
    </.detail_section>
    """
  end

  attr :label, :string, required: true
  attr :text, :string, default: nil

  defp text_block(assigns) do
    ~H"""
    <div class="mb-3 last:mb-0">
      <p class="text-muted-foreground mb-1 text-xs">{@label}</p>
      <p
        :if={@text not in [nil, ""]}
        class="whitespace-pre-wrap break-words text-sm leading-relaxed"
        phx-no-format
      >{@text}</p>
      <p :if={@text in [nil, ""]} class="text-muted-foreground text-sm">—</p>
    </div>
    """
  end

  attr :item, :map, required: true
  attr :ctx, :map, required: true

  # What belongs to an item beyond its own fields.
  defp extra(%{item: %{kind: :form}} = assigns) do
    default? = assigns.item.key == assigns.ctx.default_form

    used_by =
      for item <- of_kind(assigns.ctx.items, :ticket_type),
          item.data["form"] == assigns.item.key or (item.data["form"] == nil and default?),
          do: item

    assigns = assign(assigns, used_by: used_by, questions: assigns.item.data["questions"] || [])

    ~H"""
    <.detail_section title={gettext("Questions")}>
      <p :if={@questions == []} class="text-muted-foreground text-sm">{gettext("No questions")}</p>
      <ol class="divide-y rounded-lg border">
        <.question :for={{q, i} <- Enum.with_index(@questions, 1)} question={q} number={i} />
      </ol>
    </.detail_section>

    <.detail_section title={gettext("Used by")}>
      <p :if={@used_by == []} class="text-muted-foreground text-sm">{gettext("No ticket types")}</p>
      <ul class="flex flex-col gap-1 text-sm">
        <li :for={item <- @used_by}>
          <.item_link path={item.path} label={title(item)} icon={kind_icon(item.kind)} />
        </li>
      </ul>
    </.detail_section>
    """
  end

  defp extra(%{item: %{kind: :ticket_type}} = assigns) do
    ~H"""
    <.detail_section
      :if={@item.data["promo_codes"] not in [nil, []]}
      title={gettext("Unlocked by promo codes")}
    >
      <.promo_code_list promo_codes={refs(@ctx, @item, :promo_codes)} />
    </.detail_section>
    """
  end

  defp extra(assigns), do: ~H""

  attr :question, :map, required: true
  attr :number, :integer, required: true

  defp question(assigns) do
    ~H"""
    <li class="flex items-start gap-3 p-4 text-sm">
      <span class="text-muted-foreground w-5 shrink-0 tabular-nums">{@number}.</span>
      <div class="min-w-0 flex-1">
        <div class="flex flex-wrap items-center gap-2">
          <span class="font-medium">{translation(@question, "name", :primary)}</span>
          <.badge variant="outline">
            {FieldLabels.option_label(Question, :type, @question["type"])}
          </.badge>
          <.badge :if={@question["required"]} variant="secondary">
            {FieldLabels.label(Question, :required)}
          </.badge>
          <.badge :if={@question["allow_other"]} variant="secondary">
            {FieldLabels.label(Question, :allow_other)}
          </.badge>
          <.badge :if={@question["sensitive"]} variant="secondary">
            {FieldLabels.label(Question, :sensitive)}
          </.badge>
        </div>
        <p :if={translation(@question, "name", :secondary)} class="text-muted-foreground">
          {translation(@question, "name", :secondary)}
        </p>
        <p
          :for={{lang, class} <- [primary: nil, secondary: "text-muted-foreground"]}
          :if={translation(@question, "description", lang)}
          class={["mt-2 whitespace-pre-wrap", class]}
          phx-no-format
        >{translation(@question, "description", lang)}</p>
        <ul :if={@question["options"] not in [nil, []]} class="mt-2 flex flex-wrap gap-1.5">
          <li :for={option <- @question["options"]} class="bg-muted rounded px-2 py-0.5 text-xs">
            {translation(option, "label", :primary)}
            <span :if={translation(option, "label", :secondary)} class="text-muted-foreground">
              / {translation(option, "label", :secondary)}
            </span>
          </li>
        </ul>
      </div>
    </li>
    """
  end

  attr :title, :string, required: true
  slot :inner_block, required: true

  defp detail_section(assigns) do
    ~H"""
    <section>
      <h3 class="mb-3 text-sm font-medium">{@title}</h3>
      {render_slot(@inner_block)}
    </section>
    """
  end

  attr :field, :atom, required: true
  attr :value, :any, required: true
  attr :ref?, :boolean, default: false
  attr :item, :map, required: true
  attr :ctx, :map, required: true

  # A ticket type without a form gets the event's default form: the one
  # `event.default_form` names, or one created with the event.
  defp value(%{value: nil, field: :form, item: %{kind: :ticket_type}} = assigns) do
    assigns =
      assign(assigns,
        default: Root.ref_entry(assigns.ctx.spec, Event, :default_form, assigns.ctx.default_form)
      )

    ~H"""
    <.item_link :if={@default} path={@default.path} label={gettext("Event default form")} />
    <span :if={!@default}>
      {gettext("Event default form (the standard form created with the event)")}
    </span>
    """
  end

  defp value(%{value: nil} = assigns), do: ~H|<span class="text-muted-foreground"></span>|

  defp value(%{field: :promo_codes} = assigns) do
    ~H"""
    <span :if={@value == []} class="text-muted-foreground">—</span>
    <span class="inline-flex flex-wrap gap-1">
      <.code_chip :for={pc <- refs(@ctx, @item, :promo_codes)} code={pc.data["code"]} />
    </span>
    """
  end

  defp value(%{ref?: true} = assigns) do
    ~H"""
    <span class="inline-flex flex-wrap gap-x-3">
      <.item_link :for={entry <- refs(@ctx, @item, @field)} path={entry.path} label={title(entry)} />
    </span>
    """
  end

  # Stored images are S3 keys ("uploads/<uuid>"), served through imgproxy.
  # The value comes from the spec, so it is never used as a link.
  defp value(%{field: :image_url} = assigns) do
    assigns = assign(assigns, src: image_src(assigns.value))

    ~H"""
    <img :if={@src} src={@src} alt="" class="mb-2 max-h-40 rounded-md border" />
    <span class="text-muted-foreground break-all text-xs">{@value}</span>
    """
  end

  defp value(%{field: :price} = assigns), do: ~H"{@value} kr"
  defp value(%{value: true} = assigns), do: ~H|{gettext("Yes")}|
  defp value(%{value: false} = assigns), do: ~H|{gettext("No")}|

  defp value(assigns), do: ~H"{format_value(@value)}"

  attr :path, :string, required: true
  attr :label, :string, required: true
  attr :icon, :string, default: nil

  defp item_link(assigns) do
    ~H"""
    <button
      type="button"
      class="text-left underline underline-offset-2"
      phx-click="select"
      phx-value-path={@path}
    >
      <.icon :if={@icon} name={@icon} class="text-muted-foreground size-4 mr-1 align-text-bottom" />
      {@label}<.icon name="hero-arrow-right" class="size-3 ml-1 align-baseline" />
    </button>
    """
  end

  # The item a warning path points into, e.g.
  # "batches[0].releases[0].opens_at" -> "batches[0].releases[0]".
  defp item_path(path, items) do
    items
    |> Enum.map(& &1.path)
    |> Enum.filter(&String.starts_with?(path, &1 <> "."))
    |> Enum.max_by(&String.length/1, fn -> nil end)
  end

  defp has_warning?(path, ctx),
    do: Enum.any?(ctx.warnings, fn {p, _} -> item_path(p, ctx.items) == path end)

  defp sv_twin?(key, keys), do: Enum.any?(keys, &(:"#{&1}_sv" == key))

  defp of_kind(items, kind), do: Enum.filter(items, &(&1.kind == kind))

  # The entries that `item`'s ref names, with their kind (nil when they can't
  # be opened). Decode checked that every key exists.
  defp refs(ctx, item, ref) do
    for key <- List.wrap(item.data[to_string(ref)]) do
      entry = Root.ref_entry(ctx.spec, item.schema, ref, key)
      Map.put(entry, :kind, @kinds[entry.schema])
    end
  end

  defp title(%{key: key, data: data}) when key != nil,
    do: translation(data, "name", :primary) || key

  defp title(%{data: data}), do: translation(data, "name", :primary) || gettext("(no name)")

  # Spec text fields come in pairs, `name` (English) and `name_sv` (Swedish).
  # The primary language is the current locale; the other is secondary.
  defp languages do
    langs = [{"", gettext("English")}, {"_sv", gettext("Swedish")}]
    if Gettext.get_locale(TikiWeb.Gettext) == "sv", do: Enum.reverse(langs), else: langs
  end

  # The primary translation falls back to the secondary one when missing;
  # the secondary is nil when it is missing or no different.
  defp translation(data, field, lang) do
    [primary, secondary] =
      for {suffix, _} <- languages(), do: presence(data["#{field}#{suffix}"])

    case lang do
      :primary -> primary || secondary
      :secondary -> if primary && secondary != primary, do: secondary
    end
  end

  defp presence(""), do: nil
  defp presence(value), do: value

  # A field and its Swedish twin (if any), in language order.
  defp row_keys(key, keys) do
    for {suffix, _} <- languages(), k = :"#{key}#{suffix}", k in keys, do: k
  end

  defp kind_icon(:event), do: "hero-calendar"
  defp kind_icon(:form), do: "hero-document-text"
  defp kind_icon(:batch), do: "hero-rectangle-stack"
  defp kind_icon(:ticket_type), do: "hero-ticket"
  defp kind_icon(:release), do: "hero-clock"

  defp kind_label(:event), do: gettext("Event")
  defp kind_label(:form), do: gettext("Form")
  defp kind_label(:batch), do: gettext("Batch")
  defp kind_label(:ticket_type), do: gettext("Ticket type")
  defp kind_label(:release), do: gettext("Release")

  # Spec times are strings; show them in Stockholm time.
  defp format_value(value) when is_binary(value) do
    case format_time(value) do
      "" -> value
      time -> time
    end
  end

  defp format_value(value), do: to_string(value)

  # A stored key (a relative path) goes through imgproxy, an https URL is
  # shown as it is, and anything else isn't shown.
  defp image_src("https://" <> _ = url), do: url

  defp image_src(value) do
    if value =~ ~r"^[A-Za-z0-9_\-]+(/[A-Za-z0-9_\-.]+)*$",
      do: TikiWeb.LiveHelpers.image_url(value, width: 600)
  end

  defp format_time(time) do
    case DatetimeStockholm.cast(time) do
      {:ok, %DateTime{} = dt} ->
        dt |> DateTime.shift_zone!("Europe/Stockholm") |> Calendar.strftime("%Y-%m-%d %H:%M")

      _ ->
        ""
    end
  end

  # "batches[0].ticket_types[1]" -> "batches-0-ticket_types-1"
  defp dom_id(path), do: path |> String.replace(~r/[^A-Za-z0-9_]+/, "-") |> String.trim("-")
end
