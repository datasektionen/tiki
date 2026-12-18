defmodule TikiWeb.AdminLive.Attendees.Index do
  use TikiWeb, :live_view

  alias Tiki.Events
  alias Tiki.Forms
  alias TikiWeb.AdminLive.Attendees.Columns
  alias Tiki.Orders
  alias Tiki.Localizer
  alias Tiki.Tickets

  import TikiWeb.Component.Badge
  import TikiWeb.Component.Copy
  import TikiWeb.Component.DataTable
  import TikiWeb.Component.Sheet
  import TikiWeb.Component.TicketTypePicker

  @page_size 50

  def render(assigns) do
    # shown with types picked, or added from the filter menu to pick them
    assigns =
      assign(assigns,
        ticket_type_chip?: assigns.ticket_types != [] or "ticket_type" in assigns.adding,
        answer_chips: answer_chips(assigns)
      )

    ~H"""
    <div class="flex min-w-0 flex-col gap-4">
      <h1 class="text-2xl font-semibold text-foreground">{gettext("Attendees")}</h1>

      <.form for={%{}} id="attendee-search" phx-change="filter" class="flex flex-col gap-2">
        <div class="@container relative flex flex-row items-center gap-2">
          <.leading_logo_input
            name="q"
            value={@params["q"]}
            type="text"
            phx-debounce="300"
            placeholder={gettext("Search")}
            class="min-w-0 flex-1 sm:max-w-sm"
          />

          <.dropdown id="add-filter" panel_class="sm:w-60">
            <:trigger>
              <.icon name="hero-funnel-mini" class="size-4 sm:mr-1.5" />
              <span class="sr-only sm:not-sr-only">{gettext("Filter")}</span>
            </:trigger>
            <.dropdown_item
              id="add-ticket-type-filter"
              phx-click={
                JS.push("add_filter", value: %{filter: "ticket_type"})
                |> JS.hide(to: "#add-filter-panel")
              }
            >
              <.icon name="hero-ticket-mini" class="size-4 text-muted-foreground" />
              {gettext("Ticket type")}
            </.dropdown_item>
            <%= for {filter, label, options} <- choice_filters() do %>
              <.dropdown_label label={label} />
              <.dropdown_item
                :for={{value, option_label} <- options}
                id={"set-#{filter}-#{value}"}
                active={@params[filter] == value}
                phx-click={
                  JS.push("set_filter", value: %{filter: filter, value: value})
                  |> JS.hide(to: "#add-filter-panel")
                }
              >
                {option_label}
              </.dropdown_item>
            <% end %>
            <%= if @anonymized do %>
              <.dropdown_label label={gettext("Form answers")} />
              <p id="answers-anonymized-note" class="px-2 py-1.5 text-muted-foreground">
                {gettext("Anonymised on %{date}",
                  date: date_to_string(@event.form_answers_anonymized_at)
                )}
              </p>
            <% end %>
            <%= if @answer_questions != [] do %>
              <.dropdown_label label={gettext("Form answers")} />
              <.dropdown_item
                :for={question <- @answer_questions}
                id={"add-answer-filter-#{question.id}"}
                phx-click={
                  JS.push("add_filter", value: %{filter: "q#{question.id}"})
                  |> JS.hide(to: "#add-filter-panel")
                }
              >
                <span class="truncate" title={question.name}>{question.name}</span>
              </.dropdown_item>
            <% end %>
          </.dropdown>

          <div class="ml-auto">
            <.column_picker
              id="columns"
              columns={@columns}
              visible={@visible}
              default={Columns.default()}
              path={list_path(@event)}
              params={@params}
            />
          </div>
        </div>

        <%!-- the active filters, and ones added that have no value yet --%>
        <div
          :if={@ticket_type_chip? or @answer_chips != [] or chosen_filters(@params) != []}
          id="filter-chips"
          class="relative flex flex-wrap items-center gap-2"
        >
          <div
            :if={@ticket_type_chip?}
            id="ticket-type-chip"
            class="flex items-center"
          >
            <.ticket_type_picker
              id="ticket-types"
              batch_tree={@batch_tree}
              selected={@ticket_types}
              class="h-8 rounded-r-none border-r-0"
            />
            <.remove_filter_button
              on_remove={JS.push("remove_filter", value: %{filter: "ticket_type"})}
              class="h-8 rounded-r-md border border-input px-2"
            />
          </div>
          <.filter_chip
            :for={{filter, label, value_label} <- chosen_filters(@params)}
            id={"#{filter}-chip"}
            label={label}
            value={value_label}
            on_remove={JS.push("remove_filter", value: %{filter: filter})}
          />
          <.option_filter
            :for={question <- @answer_chips}
            id={"answer-#{question.id}"}
            label={question.name}
            name={"answer[#{question.id}][]"}
            options={Map.get(@answer_counts, question.id, [])}
            selected={answered(@params, question)}
            search={question.type in [:text, :text_area] or question.allow_other}
            on_remove={JS.push("remove_filter", value: %{filter: "q#{question.id}"})}
          />
        </div>
      </.form>

      <div class="@container relative flex items-center justify-between gap-2 text-xs">
        <p id="attendee-count" data-count={@page.total_count} class="text-muted-foreground">
          {ngettext("1 ticket", "%{formatted} tickets", @page.total_count,
            formatted: format_number(@page.total_count)
          )}
        </p>
        <div class="flex items-center gap-3">
          <button
            :if={@new_tickets > 0}
            type="button"
            id="show-new-tickets"
            phx-click="show_new"
            class="inline-flex items-center gap-1 font-medium text-foreground hover:underline"
          >
            <.icon name="hero-arrow-path-mini" class="size-3.5" />
            {ngettext("Show 1 new ticket", "Show %{count} new tickets", @new_tickets)}
          </button>
          <.dropdown id="export" align="right" panel_class="sm:w-48" trigger_class="h-7 px-2 text-xs">
            <:trigger>
              <.icon name="hero-arrow-down-tray-mini" class="mr-1 size-3.5" />
              {gettext("Export")}
            </:trigger>
            <.copy_button
              id="copy-attendees"
              event="copy_rows"
              class="flex w-full items-center gap-2 rounded-md px-2 py-1.5 text-left hover:bg-accent"
            >
              <.icon name="hero-clipboard-document" class="size-4 text-muted-foreground" />
              <.copy_label>{gettext("Copy table")}</.copy_label>
            </.copy_button>
            <.link
              id="download-attendees"
              download
              href={~p"/admin/events/#{@event}/attendees/export?#{Map.delete(@params, "page")}"}
              class="flex w-full items-center gap-2 rounded-md px-2 py-1.5 hover:bg-accent"
            >
              <.icon name="hero-arrow-down-tray-mini" class="size-4 text-muted-foreground" />
              {gettext("Download CSV")}
            </.link>
          </.dropdown>
        </div>
      </div>

      <.data_table
        id="tickets"
        label={gettext("Attendees")}
        rows={@streams.tickets}
        columns={@visible}
        path={list_path(@event)}
        params={@params}
        row_patch={&~p"/admin/events/#{@event}/attendees/#{&1}?#{@params}"}
      >
        <:cell :let={{column, ticket}}>
          <.cell column={column} ticket={ticket} anonymized={@anonymized} />
        </:cell>
        <:empty>{gettext("No tickets")}</:empty>
      </.data_table>

      <.pagination
        id="attendees-pagination"
        page={@page}
        path={list_path(@event)}
        params={@params}
      />

      <.sheet :if={@live_action == :show}>
        <.sheet_content
          show
          id="ticket-sheet"
          side="right"
          class="w-full sm:max-w-xl"
          on_cancel={JS.patch(list_path(@event, @params))}
        >
          <.live_component
            id="ticket-detail"
            module={TikiWeb.AdminLive.Attendees.TicketComponent}
            ticket_id={@ticket_id}
            event={@event}
            anonymized={@anonymized}
            list_params={@params}
            current_scope={@current_scope}
          />
        </.sheet_content>
      </.sheet>
    </div>
    """
  end

  def mount(%{"event_id" => event_id}, _session, socket) do
    event =
      Events.get_event!(event_id)
      |> Localizer.localize()

    with :ok <- Tiki.Policy.authorize(:event_view, socket.assigns.current_user, event) do
      if connected?(socket), do: Orders.subscribe(event_id, :purchases)

      {:ok,
       socket
       |> assign(event: event, params: nil, adding: MapSet.new())
       |> assign(anonymized: Tiki.Forms.anonymized?(event))
       |> assign(batch_tree: Tickets.list_batch_tree(event.id))
       |> assign_questions(Columns.questions(socket.assigns.current_scope, event))
       |> assign(:page_title, gettext("Attendees"))
       |> assign_breadcrumbs([
         {"Dashboard", ~p"/admin"},
         {"Events", ~p"/admin/events"},
         {event.name, ~p"/admin/events/#{event.id}"},
         {"Attendees", ~p"/admin/events/#{event.id}/attendees"}
       ])}
    else
      {:error, :unauthorized} ->
        {:ok,
         socket
         |> put_flash(:error, gettext("You are not authorized to do that."))
         |> redirect(to: ~p"/admin")}
    end
  end

  # The URL is the state, so other pages can link to e.g. ?ticket_type=<id>.
  # Opening a ticket only changes the sheet, the list stays as it is.
  def handle_params(params, _url, socket) do
    # anonymised answers aren't linked to tickets any more
    drop = if socket.assigns.anonymized, do: ["answer"], else: []
    list_params = params |> Map.drop(["event_id", "ticket_id" | drop]) |> list_url_params()

    socket =
      if list_params == socket.assigns.params,
        do: socket,
        else:
          socket |> assign_list_params(list_params) |> load_attendees() |> assign_answer_counts()

    {:noreply, assign(socket, ticket_id: params["ticket_id"])}
  end

  defp assign_list_params(socket, params) do
    assign(socket,
      params: params,
      ticket_types: Orders.ticket_type_ids(params["ticket_type"]),
      visible: Columns.visible(socket.assigns.columns, params)
    )
  end

  defp load_attendees(socket) do
    %{current_scope: scope, event: event, params: params} = socket.assigns
    page = Orders.list_attendees(scope, event, params, page_size: @page_size)

    socket
    |> assign(new_tickets: 0)
    |> stream_page(:tickets, page)
  end

  # The form has the search and the pickers of the chips; the rest of the URL
  # stays.
  def handle_event("filter", form_params, socket),
    do: {:noreply, patch_list(socket, Map.merge(socket.assigns.params, form_params))}

  # A filter that's picked in its chip shows the chip before it has a value:
  # `ticket_type`, or `q<question id>` for the answers.
  def handle_event("add_filter", %{"filter" => filter}, socket),
    do: {:noreply, socket |> update(:adding, &MapSet.put(&1, filter)) |> assign_answer_counts()}

  # (list_attendees/4 ignores params it doesn't know)
  def handle_event("set_filter", %{"filter" => filter, "value" => value}, socket),
    do: {:noreply, patch_list(socket, Map.put(socket.assigns.params, filter, value))}

  def handle_event("remove_filter", %{"filter" => filter}, socket) do
    params =
      case filter do
        "q" <> id -> Map.update(socket.assigns.params, "answer", %{}, &Map.delete(&1, id))
        filter -> Map.delete(socket.assigns.params, filter)
      end

    {:noreply,
     socket
     |> update(:adding, &MapSet.delete(&1, filter))
     |> patch_list(params)}
  end

  def handle_event("show_new", _params, socket), do: {:noreply, load_attendees(socket)}

  # the rows of every page, with the visible columns, for the copy button
  def handle_event("copy_rows", _params, socket) do
    %{current_scope: scope, event: event, params: params, visible: visible} = socket.assigns
    tickets = Orders.list_all_attendees(scope, event, params)

    {:reply, %{text: visible |> Columns.rows(tickets) |> Columns.to_tsv()}, socket}
  end

  # a new search or filter starts on the first page
  defp patch_list(socket, params) do
    params = params |> list_url_params() |> Map.delete("page")
    push_patch(socket, to: list_path(socket.assigns.event, params))
  end

  defp list_path(event, params \\ %{}), do: ~p"/admin/events/#{event}/attendees?#{params}"

  # New purchases don't move the list while someone reads it: they add up on a
  # button that reloads the page in place, like GitHub and Twitter.
  def handle_info({:order_confirmed, order}, socket),
    do: {:noreply, update(socket, :new_tickets, &(&1 + length(order.tickets)))}

  def handle_info({TikiWeb.AdminLive.Attendees.TicketComponent, {:updated, ticket}}, socket),
    do: {:noreply, stream_insert(socket, :tickets, ticket)}

  ## Filters

  # The filters with one value of a few, as {param, label, [{value, label}]}.
  defp choice_filters do
    [
      {"checked_in", gettext("Checked in"), [{"yes", gettext("Yes")}, {"no", gettext("No")}]},
      {"details", gettext("Details"),
       [{"filled", gettext("Filled in")}, {"missing", gettext("Missing")}]}
    ]
  end

  # {param, label, value label} of the choice filters in the params
  defp chosen_filters(params) do
    for {filter, label, options} <- choice_filters(),
        {value, value_label} <- options,
        params[filter] == value,
        do: {filter, label, value_label}
  end

  ## Answers

  # The questions of the event's forms, as columns, and the ones to filter by.
  defp assign_questions(socket, questions) do
    assign(socket,
      columns: Columns.all(questions),
      answer_questions:
        Enum.filter(questions, &(&1.type in [:select, :multi_select, :text, :text_area])),
      answer_counts: %{}
    )
  end

  # the questions with an answer filter, or added to pick one
  defp answer_chips(%{answer_questions: questions, params: params, adding: adding}) do
    Enum.filter(
      questions,
      &(Map.has_key?(params["answer"] || %{}, "#{&1.id}") or "q#{&1.id}" in adding)
    )
  end

  defp answered(params, question), do: get_in(params, ["answer", "#{question.id}"]) || []

  # How many each answer would add, for the questions with a chip.
  defp assign_answer_counts(socket) do
    %{current_scope: scope, event: event, params: params} = socket.assigns

    counts =
      for question <- answer_chips(socket.assigns),
          into: %{},
          do: {question.id, Orders.count_answers(scope, event, question, params)}

    assign(socket, answer_counts: counts)
  end

  ## Cells

  attr :column, :map, required: true
  attr :ticket, :map, required: true
  attr :anonymized, :boolean, default: false

  defp cell(%{column: %{key: "name"}} = assigns) do
    ~H"""
    <span class="truncate text-sm font-medium text-foreground">{@ticket.name}</span>
    <span
      :if={!@ticket.form_response and not @anonymized}
      id={"missing-details-#{@ticket.id}"}
      title={gettext("Has not filled in ticket information")}
    >
      <.icon name="hero-exclamation-triangle-mini" class="size-4 shrink-0 text-amber-500" />
    </span>
    """
  end

  defp cell(%{column: %{key: "email"}} = assigns),
    do: ~H|<span class="truncate text-muted-foreground">{@ticket.email}</span>|

  defp cell(%{column: %{key: "ticket_type"}} = assigns) do
    ~H"""
    <.badge variant="outline" class="truncate">
      {Localizer.localize(@ticket.ticket_type).name}
    </.badge>
    """
  end

  defp cell(%{column: %{key: "purchased"}} = assigns) do
    ~H"""
    <time class="whitespace-nowrap text-muted-foreground" datetime={@ticket.order.inserted_at}>
      {Calendar.strftime(Columns.local_time(@ticket.order.inserted_at), "%b %d %H:%M")}
    </time>
    """
  end

  defp cell(%{column: %{key: "checked_in"}} = assigns) do
    ~H"""
    <span :if={@ticket.checked_in_at} class="inline-flex items-center gap-1 text-success">
      <.icon name="hero-check-circle-mini" class="size-4" />
      {Calendar.strftime(Columns.local_time(@ticket.checked_in_at), "%H:%M")}
    </span>
    <span :if={!@ticket.checked_in_at} class="text-muted-foreground">–</span>
    """
  end

  defp cell(%{column: %{question: question}} = assigns) do
    assigns = assign(assigns, text: Forms.answer_text(assigns.ticket.form_response, question))

    ~H"""
    <span :if={@text} class="truncate text-foreground" title={@text}>{@text}</span>
    <span :if={!@text} class="text-muted-foreground">–</span>
    """
  end
end
