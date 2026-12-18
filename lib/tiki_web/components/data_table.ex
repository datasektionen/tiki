defmodule TikiWeb.Component.DataTable do
  @moduledoc """
  The pieces of a list page with a table: the table itself, sortable headers, a
  column picker, dropdowns, and the chips of the active filters. They render
  what they're given; the page keeps the state in its URL params.
  """
  use TikiWeb.Component
  import TikiWeb.Component.Button
  import TikiWeb.Component.Icon

  @doc ~S"""
  A table of streamed rows. From `md` up the columns line up (one CSS grid, the
  rows are subgrids), and the table scrolls sideways when the columns' minimum
  widths don't fit, with the first column fixed. Below `md` every row is a card:
  the first column on top, the others as `label value` lines.

  Columns are maps with `:key`, `:label`, `:width` (a grid track, like
  `"minmax(10rem, 1fr)"`) and `:sortable`. Sortable headers link to `path` with
  the `params` and the next `sort`: ascending, descending, then the default.

  ## Examples

      <.data_table
        id="tickets"
        rows={@streams.tickets}
        columns={@visible}
        path={~p"/admin/events/#{@event}/attendees"}
        params={@params}
        row_patch={fn ticket -> ~p"/admin/events/#{@event}/attendees/#{ticket}" end}
      >
        <:cell :let={{column, ticket}}>{Map.get(ticket, column.key)}</:cell>
        <:empty>No tickets</:empty>
      </.data_table>
  """
  attr :id, :string, required: true, doc: "the id of the rows' stream container"
  attr :rows, :any, required: true, doc: "a stream"
  attr :columns, :list, required: true
  attr :label, :string, default: nil, doc: "for screen readers"
  attr :path, :string, required: true, doc: "the list's path, for the sort links"
  attr :params, :map, default: %{}, doc: "the list's params; `sort` is `key` or `-key`"
  attr :row_patch, :any, required: true, doc: "the path a row opens"
  slot :cell, required: true, doc: "a cell, given `{column, row}`"
  slot :empty

  def data_table(assigns) do
    assigns = assign(assigns, sort: assigns.params["sort"])

    ~H"""
    <div class="overflow-x-auto rounded-xl border border-border bg-card">
      <div
        role="table"
        aria-label={@label}
        class="md:grid md:w-full md:min-w-min md:grid-cols-(--table-cols)"
        style={"--table-cols: #{Enum.map_join(@columns, " ", & &1.width)}"}
      >
        <div
          role="row"
          class="hidden border-b border-border text-sm font-medium text-muted-foreground md:col-span-full md:grid md:grid-cols-subgrid"
        >
          <div
            :for={{column, index} <- Enum.with_index(@columns)}
            role="columnheader"
            data-column={column.key}
            aria-sort={aria_sort(sort_direction(@sort, column.key))}
            title={column.label}
            class={["flex h-12 min-w-0 items-center px-4", index == 0 && "sticky left-0 z-10 bg-card"]}
          >
            <.link
              :if={column.sortable}
              patch={url(@path, sort_params(@params, column.key))}
              class="inline-flex min-w-0 items-center gap-1 hover:text-foreground"
            >
              <span class="truncate">{column.label}</span>
              <.icon
                :if={sort_direction(@sort, column.key) == :asc}
                name="hero-chevron-up-mini"
                class="size-3.5 shrink-0"
              />
              <.icon
                :if={sort_direction(@sort, column.key) == :desc}
                name="hero-chevron-down-mini"
                class="size-3.5 shrink-0"
              />
            </.link>
            <span :if={!column.sortable} class="truncate">{column.label}</span>
          </div>
        </div>

        <div
          id={@id}
          phx-update="stream"
          role="rowgroup"
          class="divide-y divide-border md:col-span-full md:grid md:grid-cols-subgrid"
        >
          <div
            id={"#{@id}-empty"}
            class="hidden p-6 text-center text-sm text-muted-foreground only:block md:col-span-full"
          >
            {render_slot(@empty)}
          </div>
          <.link
            :for={{id, row} <- @rows}
            id={id}
            role="row"
            patch={@row_patch.(row)}
            class="group block p-4 hover:bg-muted/50 md:col-span-full md:grid md:grid-cols-subgrid md:p-0"
          >
            <%= for {column, index} <- Enum.with_index(@columns) do %>
              <%!-- The fixed first column needs a background of its own to scroll
                   over the others; the hover shade goes on top of it. --%>
              <div
                :if={index == 0}
                role="cell"
                class="relative flex min-w-0 items-center gap-2 bg-card *:relative *:min-w-0 before:absolute before:inset-0 before:content-[''] group-hover:before:bg-muted/50 md:sticky md:left-0 md:p-4"
              >
                {render_slot(@cell, {column, row})}
              </div>
              <div
                :if={index > 0}
                role="cell"
                class="mt-1 flex min-w-0 items-baseline gap-2 text-sm *:min-w-0 md:mt-0 md:items-center md:p-4"
              >
                <span class="max-w-[40%] shrink-0 truncate text-xs text-muted-foreground md:hidden">
                  {column.label}
                </span>
                {render_slot(@cell, {column, row})}
              </div>
            <% end %>
          </.link>
        </div>
      </div>
    </div>
    """
  end

  defp sort_direction("-" <> key, key), do: :desc
  defp sort_direction(key, key), do: :asc
  defp sort_direction(_sort, _key), do: nil

  # the params after clicking the header of `key`: ascending, descending, then
  # the default order; back on the first page
  defp sort_params(params, key) do
    params = Map.delete(params, "page")

    case sort_direction(params["sort"], key) do
      nil -> Map.put(params, "sort", key)
      :asc -> Map.put(params, "sort", "-" <> key)
      :desc -> Map.delete(params, "sort")
    end
  end

  defp aria_sort(:asc), do: "ascending"
  defp aria_sort(:desc), do: "descending"
  defp aria_sort(nil), do: nil

  @doc """
  A button that opens a panel below it; clicking elsewhere closes it.
  Put it in a `@container relative` row.
  """
  attr :id, :string, required: true
  attr :align, :string, default: "left", values: ~w(left right)
  attr :panel_class, :string, default: "sm:w-56"
  attr :trigger_class, :string, default: "h-10"
  slot :trigger, required: true
  slot :inner_block, required: true

  def dropdown(assigns) do
    ~H"""
    <div id={@id} class="sm:relative" phx-click-away={JS.hide(to: "##{@id}-panel")}>
      <.button
        type="button"
        variant="outline"
        class={@trigger_class}
        phx-click={JS.toggle(to: "##{@id}-panel")}
      >
        {render_slot(@trigger)}
      </.button>
      <div
        id={"#{@id}-panel"}
        class={[
          "absolute top-full z-20 mt-1 hidden max-h-112 overflow-y-auto rounded-md border border-border bg-background p-1 text-sm shadow-md max-sm:inset-x-0",
          if(@align == "right", do: "sm:right-0", else: "sm:right-0 @2xl:right-auto @2xl:left-0"),
          @panel_class
        ]}
      >
        {render_slot(@inner_block)}
      </div>
    </div>
    """
  end

  @doc """
  An item in a dropdown, with a check when it's `active`. It's a button: give it
  a `phx-click`.
  """
  attr :active, :boolean, default: false
  attr :rest, :global
  slot :inner_block, required: true

  def dropdown_item(assigns) do
    ~H"""
    <button
      type="button"
      class="flex w-full items-center justify-between gap-2 rounded-md px-2 py-1.5 text-left hover:bg-accent"
      {@rest}
    >
      <span class="flex min-w-0 items-center gap-2">{render_slot(@inner_block)}</span>
      <.icon :if={@active} name="hero-check-mini" class="size-4 shrink-0" />
    </button>
    """
  end

  @doc """
  A heading for a group of dropdown items, with a line above it.
  """
  attr :label, :string, required: true

  def dropdown_label(assigns) do
    ~H"""
    <div class="my-1 border-t border-border first:hidden"></div>
    <p class="px-2 py-1 text-xs text-muted-foreground">{@label}</p>
    """
  end

  @doc """
  An active filter, `label: value`, with a button that removes it.
  """
  attr :id, :string, required: true
  attr :label, :string, required: true
  attr :value, :string, required: true
  attr :on_remove, JS, required: true

  def filter_chip(assigns) do
    ~H"""
    <span
      id={@id}
      class="inline-flex h-8 items-center gap-1 rounded-md border border-input bg-background pl-3 text-sm"
    >
      <span class="text-muted-foreground">{@label}:</span>
      <span class="max-w-48 truncate font-medium" title={@value}>{@value}</span>
      <.remove_filter_button on_remove={@on_remove} />
    </span>
    """
  end

  @doc """
  The × of a filter chip, also for chips with a picker of their own.
  """
  attr :on_remove, JS, required: true
  attr :class, :string, default: "h-full px-2"

  def remove_filter_button(assigns) do
    ~H"""
    <button
      type="button"
      phx-click={@on_remove}
      aria-label={gettext("Remove filter")}
      class={["flex items-center text-muted-foreground hover:text-foreground", @class]}
    >
      <.icon name="hero-x-mark-mini" class="size-4" />
    </button>
    """
  end

  @doc """
  A filter chip whose dropdown has a checkbox per option, with how many rows
  have it, for a filter form: checkboxes named `name` (like `answer[12][]`), and
  a hidden empty one, so unticking the last still sends the key.

  Options are `{value, label, count}`; `selected` the ticked values (compared
  in lower case). With `search`, the list shows the `limit` first options and
  the ticked ones, and a search box narrows them in the browser, without a
  request, with a button that ticks all it shows.
  Put it in a `relative` container.
  """
  attr :id, :string, required: true
  attr :label, :string, required: true
  attr :name, :string, required: true
  attr :options, :list, required: true
  attr :selected, :list, default: []
  attr :search, :boolean, default: false
  attr :limit, :integer, default: 15
  attr :on_remove, JS, required: true

  def option_filter(assigns) do
    selected = MapSet.new(assigns.selected, &String.downcase/1)
    checked? = &MapSet.member?(selected, String.downcase(&1))

    options =
      if assigns.search,
        do:
          Enum.take(assigns.options, assigns.limit) ++
            Enum.filter(Enum.drop(assigns.options, assigns.limit), &checked?.(elem(&1, 0))),
        else: assigns.options

    assigns = assign(assigns, options: options, checked?: checked?, count: MapSet.size(selected))

    ~H"""
    <div id={@id} class="flex items-center sm:relative" phx-click-away={JS.hide(to: "##{@id}-panel")}>
      <.button
        type="button"
        variant="outline"
        class="h-8 rounded-r-none border-r-0"
        phx-click={JS.toggle(to: "##{@id}-panel")}
      >
        <span class="max-w-48 truncate" title={@label}>{@label}</span>
        <span
          :if={@count > 0}
          class="ml-2 rounded-full bg-primary px-1.5 text-xs text-primary-foreground tabular-nums"
        >
          {@count}
        </span>
        <.icon name="hero-chevron-down-mini" class="ml-1 size-4 text-muted-foreground" />
      </.button>
      <.remove_filter_button on_remove={@on_remove} class="h-8 rounded-r-md border border-input px-2" />

      <div
        id={"#{@id}-panel"}
        phx-hook=".OptionSearch"
        class="absolute top-full z-20 mt-1 hidden overflow-hidden rounded-md border border-border bg-background text-sm shadow-md max-sm:inset-x-0 sm:left-0 sm:w-80"
      >
        <input type="hidden" name={@name} value="" />
        <%!-- ignored by updates, so the search stays as typed --%>
        <div
          :if={@search}
          id={"#{@id}-search"}
          phx-update="ignore"
          class="flex items-center gap-2 border-b border-border p-2"
        >
          <input
            type="search"
            data-search
            placeholder={gettext("Search answers")}
            class="h-8 min-w-0 flex-1 rounded-md border border-input bg-background px-2 text-sm focus:ring-2 focus:ring-ring focus:outline-hidden"
          />
          <button
            type="button"
            data-check-visible
            class="shrink-0 text-xs text-muted-foreground hover:text-foreground hover:underline"
          >
            {gettext("Select all")}
          </button>
        </div>
        <div class="max-h-80 overflow-y-auto p-1">
          <label
            :for={{value, label, count} <- @options}
            data-option={String.downcase(label)}
            class="flex cursor-pointer items-center gap-3 rounded-md p-2 hover:bg-accent"
          >
            <input
              type="checkbox"
              name={@name}
              value={value}
              checked={@checked?.(value)}
              class="size-4 rounded-sm border-primary bg-background text-primary shadow-sm checked:bg-primary focus:ring-0 dark:checked:bg-dark-checkmark dark:checked:text-primary"
            />
            <span class="flex-1 truncate" title={label}>{label}</span>
            <span class="text-muted-foreground tabular-nums">{count}</span>
          </label>
          <p :if={@options == []} class="p-2 text-muted-foreground">
            {gettext("No answers")}
          </p>
        </div>
      </div>

      <script :type={Phoenix.LiveView.ColocatedHook} name=".OptionSearch">
        // Narrows the options to the search, again after every update, and ticks
        // the ones shown. The search box has no name: it's not part of the filter.
        // Without a search box it does nothing (phx-hook has to be literal).
        export default {
          mounted() {
            this.search = this.el.querySelector("[data-search]")
            if (!this.search) return
            // not a filter change, and Enter doesn't submit the form
            this.search.addEventListener("input", (e) => {
              e.stopPropagation()
              this.narrow()
            })
            this.search.addEventListener("change", (e) => e.stopPropagation())
            this.search.addEventListener("keydown", (e) => e.key === "Enter" && e.preventDefault())
            this.el.querySelector("[data-check-visible]").addEventListener("click", () => {
              const boxes = this.shown().map((o) => o.querySelector("input[type=checkbox]"))
              if (boxes.length === 0) return
              boxes.forEach((box) => (box.checked = true))
              boxes[0].dispatchEvent(new Event("input", { bubbles: true }))
            })
          },
          updated() { this.search && this.narrow() },
          shown() {
            return [...this.el.querySelectorAll("[data-option]")].filter((o) => !o.classList.contains("hidden"))
          },
          narrow() {
            const term = this.search.value.trim().toLowerCase()
            this.el.querySelectorAll("[data-option]").forEach((option) => {
              option.classList.toggle("hidden", term !== "" && !option.dataset.option.includes(term))
            })
          }
        }
      </script>
    </div>
    """
  end

  @doc """
  The columns a `cols` param (`email,q12`) shows: the first column always, then
  the ones named, or the `default` keys without a `cols`.
  """
  def visible_columns([first | _] = columns, cols, default) do
    keys =
      case cols do
        cols when is_binary(cols) and cols != "" -> String.split(cols, ",")
        _ -> default
      end

    Enum.filter(columns, &(&1 == first or &1.key in keys))
  end

  @doc """
  A dropdown with a checkbox for each column but the first, which is always
  shown. Each links to `path` with the `params` and the `cols` param changed;
  `default` are the keys shown without one (see `visible_columns/3`).
  """
  attr :id, :string, required: true
  attr :columns, :list, required: true
  attr :visible, :list, required: true
  attr :default, :list, required: true
  attr :path, :string, required: true
  attr :params, :map, default: %{}

  def column_picker(assigns) do
    ~H"""
    <.dropdown id={@id} align="right" panel_class="sm:w-72">
      <:trigger>
        <.icon name="hero-view-columns-mini" class="size-4 sm:mr-1.5" />
        <span class="sr-only sm:not-sr-only">{gettext("Columns")}</span>
      </:trigger>
      <.link
        :for={column <- tl(@columns)}
        patch={url(@path, cols_params(@params, @visible, @default, column.key))}
        class="flex items-center gap-3 rounded-md p-2 hover:bg-accent"
      >
        <span class={[
          "flex size-4 shrink-0 items-center justify-center rounded-sm border border-primary",
          column in @visible && "bg-primary text-primary-foreground"
        ]}>
          <.icon :if={column in @visible} name="hero-check-mini" class="size-3.5" />
        </span>
        <span class="truncate">{column.label}</span>
      </.link>
    </.dropdown>
    """
  end

  # the params with the column `key` shown or hidden; no `cols` for the default
  defp cols_params(params, [_first | visible], default, key) do
    keys = Enum.map(visible, & &1.key)
    keys = if key in keys, do: keys -- [key], else: keys ++ [key]

    if Enum.sort(keys) == Enum.sort(default),
      do: Map.delete(params, "cols"),
      else: Map.put(params, "cols", Enum.join(keys, ","))
  end

  defp url(path, params) when params == %{}, do: path
  defp url(path, params), do: path <> "?" <> Plug.Conn.Query.encode(params)
end
