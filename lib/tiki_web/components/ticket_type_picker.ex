defmodule TikiWeb.Component.TicketTypePicker do
  @moduledoc false
  use TikiWeb.Component
  import TikiWeb.Component.Button
  import TikiWeb.Component.Icon

  alias Tiki.Localizer

  @doc """
  A dropdown of an event's ticket types, grouped by batch, for a filter form. Each
  ticket type is a checkbox (`ticket_type[]`, which `list_url_params/1` joins to
  `id1,id2`). Clicking a batch ticks every ticket type under it, sub-batches too,
  or unticks them when they are all ticked already. That happens in the browser,
  so the form's `phx-change` is all a LiveView needs.
  Put it in a `relative` row.

  ## Examples

      <.ticket_type_picker
        id="ticket-types"
        batch_tree={Tickets.list_batch_tree(event.id)}
        selected={Orders.ticket_type_ids(@params["ticket_type"])}
      />
  """
  attr :id, :string, required: true
  attr :name, :string, default: "ticket_type"
  attr :batch_tree, :list, required: true, doc: "from `Tiki.Tickets.list_batch_tree/1`"
  attr :selected, :list, default: [], doc: "the selected ticket type ids"
  attr :class, :string, default: "h-10", doc: "for the toggle button"

  def ticket_type_picker(assigns) do
    assigns = assign(assigns, input_name: assigns.name <> "[]")

    ~H"""
    <div id={@id} class="sm:relative" phx-click-away={JS.hide(to: "##{@id}-panel")}>
      <.button
        type="button"
        variant="outline"
        id={"#{@id}-toggle"}
        class={@class}
        phx-click={JS.toggle(to: "##{@id}-panel")}
      >
        {gettext("Ticket types")}
        <span
          :if={@selected != []}
          class="ml-2 rounded-full bg-primary px-1.5 text-xs text-primary-foreground tabular-nums"
        >
          {length(@selected)}
        </span>
        <.icon name="hero-chevron-down-mini" class="ml-1 size-4 text-muted-foreground" />
      </.button>

      <div
        id={"#{@id}-panel"}
        class="absolute top-full z-20 mt-1 hidden overflow-hidden rounded-md border border-border bg-background shadow-md max-sm:inset-x-0 sm:left-0 sm:w-96"
      >
        <div class="max-h-112 overflow-y-auto p-2">
          <%!-- so unticking the last box still sends the key --%>
          <input type="hidden" name={@input_name} value="" />

          <.batch_node
            :for={node <- @batch_tree}
            id={@id}
            node={node}
            input_name={@input_name}
            selected={@selected}
          />
        </div>

        <div :if={@selected != []} class="border-t border-border bg-muted/50 px-2 py-1">
          <button
            type="button"
            id={"#{@id}-clear"}
            phx-click={toggle(@input_name, @selected)}
            class="rounded px-2 py-1 text-xs text-muted-foreground hover:text-foreground"
          >
            {gettext("Clear")}
          </button>
        </div>
      </div>
    </div>
    """
  end

  attr :id, :string, required: true
  attr :node, :map, required: true
  attr :input_name, :string, required: true
  attr :selected, :list, required: true

  # A batch with its ticket types and sub-batches below it, on a line like the
  # Tickets page. The batch's box is checked, mixed or empty by what's under it.
  defp batch_node(assigns) do
    ids = subtree_ids(assigns.node)
    assigns = assign(assigns, ids: ids, state: state(ids, assigns.selected))

    ~H"""
    <div class="flex flex-col">
      <button
        type="button"
        role="checkbox"
        aria-checked={aria_checked(@state)}
        id={"#{@id}-batch-#{@node.batch.id}"}
        data-state={@state}
        disabled={@ids == []}
        phx-click={toggle(@input_name, @ids)}
        class="flex w-full items-center gap-3 rounded-md p-2 text-left text-sm font-medium hover:bg-accent disabled:text-muted-foreground disabled:hover:bg-transparent"
      >
        <span class={[
          "flex size-4 shrink-0 items-center justify-center rounded-sm border border-primary shadow-sm",
          @state != :none && "bg-primary text-primary-foreground"
        ]}>
          <.icon :if={@state == :all} name="hero-check-mini" class="size-3.5" />
          <.icon :if={@state == :some} name="hero-minus-mini" class="size-3.5" />
        </span>
        {@node.batch.name}
      </button>

      <div
        :if={@node.batch.ticket_types != [] or @node.children != []}
        class="ml-4 flex flex-col border-l border-border pl-2"
      >
        <label
          :for={ticket_type <- @node.batch.ticket_types}
          class="flex cursor-pointer items-center gap-3 rounded-md p-2 text-sm hover:bg-accent"
        >
          <input
            type="checkbox"
            name={@input_name}
            value={ticket_type.id}
            checked={ticket_type.id in @selected}
            class="size-4 rounded-sm border-primary bg-background text-primary shadow-sm checked:bg-primary focus:ring-0 dark:checked:bg-dark-checkmark dark:checked:text-primary"
          />
          <span class="flex-1 truncate">{Localizer.localize(ticket_type).name}</span>
          <span class="text-muted-foreground tabular-nums">{ticket_type.price} kr</span>
        </label>

        <.batch_node
          :for={child <- @node.children}
          id={@id}
          node={child}
          input_name={@input_name}
          selected={@selected}
        />
      </div>
    </div>
    """
  end

  # The ticket type ids in a batch and the batches under it.
  defp subtree_ids(%{batch: batch, children: children}),
    do: Enum.map(batch.ticket_types, & &1.id) ++ Enum.flat_map(children, &subtree_ids/1)

  defp state(ids, selected) do
    case Enum.count(ids, &(&1 in selected)) do
      0 -> :none
      n when n == length(ids) -> :all
      _ -> :some
    end
  end

  defp aria_checked(:all), do: "true"
  defp aria_checked(:some), do: "mixed"
  defp aria_checked(:none), do: "false"

  # Handled in app.js: ticks the boxes, or unticks them if all are ticked.
  defp toggle(name, values),
    do: JS.dispatch("tiki:toggle-checkboxes", detail: %{name: name, values: values})
end
