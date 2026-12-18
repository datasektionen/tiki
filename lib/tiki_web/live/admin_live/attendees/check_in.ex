defmodule TikiWeb.AdminLive.Attendees.CheckIn do
  use TikiWeb, :live_view

  alias Tiki.Events
  alias Tiki.Orders
  alias Tiki.Tickets
  alias Tiki.Localizer

  import TikiWeb.Component.Card
  import TikiWeb.Component.Badge
  import TikiWeb.Component.Input
  import TikiWeb.Component.Tabs
  import TikiWeb.Component.Sheet
  import TikiWeb.Component.Skeleton
  import TikiWeb.Component.TicketTypePicker

  @page_size 50

  def mount(%{"event_id" => event_id}, _session, socket) do
    event =
      Events.get_event!(event_id)
      |> Localizer.localize()

    with :ok <- Tiki.Policy.authorize(:event_view, socket.assigns.current_user, event) do
      if connected?(socket) do
        Orders.subscribe(event_id, :tickets)
      end

      {:ok,
       socket
       |> assign(event: event)
       |> assign(anonymized: Tiki.Forms.anonymized?(event))
       |> assign(page_title: gettext("Check-in"))
       |> assign(batch_tree: Tickets.list_batch_tree(event.id))
       |> assign(:ticket, nil)
       |> assign_breadcrumbs([
         {"Dashboard", ~p"/admin/"},
         {"Events", ~p"/admin/events"},
         {event.name, ~p"/admin/events/#{event.id}"},
         {"Check-in", ~p"/admin/events/#{event.id}/check-in"}
       ])}
    else
      {:error, :unauthorized} ->
        {:ok,
         socket
         |> put_flash(:error, gettext("You are not authorized to do that."))
         |> redirect(to: ~p"/admin")}
    end
  end

  def handle_params(params, _url, socket) do
    %{current_scope: scope, event: event} = socket.assigns
    params = params |> Map.delete("event_id") |> list_url_params()
    page = Orders.list_attendees(scope, event, params, page_size: @page_size)

    {:noreply,
     socket
     |> assign(params: params, ticket_types: Orders.ticket_type_ids(params["ticket_type"]))
     |> assign(shown: MapSet.new(page.entries, & &1.id))
     |> stream_page(:tickets, page)}
  end

  # a new search or filter starts on the first page
  def handle_event("filter", params, socket) do
    params = params |> list_url_params() |> Map.delete("page")

    {:noreply,
     push_patch(socket, to: ~p"/admin/events/#{socket.assigns.event}/check-in?#{params}")}
  end

  def handle_event("check_in", %{"ticket_id" => ticket_id, "check_out" => false}, socket),
    do: toggle_check_in(socket, ticket_id, check_out: false)

  def handle_event("check_in", %{"ticket_id" => ticket_id}, socket),
    do: toggle_check_in(socket, ticket_id)

  def handle_event("select_ticket", %{"ticket_id" => ticket_id}, socket) do
    ticket = Orders.get_event_ticket!(socket.assigns.event.id, ticket_id)

    {:noreply, assign(socket, ticket: ticket)}
  end

  def handle_event("clear_ticket", _params, socket) do
    {:noreply, assign(socket, ticket: nil)}
  end

  defp toggle_check_in(socket, ticket_id, opts \\ []) do
    with :ok <-
           Tiki.Policy.authorize(:event_manage, socket.assigns.current_user, socket.assigns.event),
         {:ok, ticket} <- Orders.toggle_check_in(socket.assigns.event.id, ticket_id, opts) do
      {:noreply,
       update_row(socket, ticket)
       |> then(fn socket ->
         if Keyword.get(opts, :check_out, true),
           do: socket,
           else: put_flash(socket, :info, gettext("Checked in: %{name}", name: ticket.name))
       end)}
    else
      {:error, :unauthorized} ->
        {:noreply, put_flash(socket, :error, gettext("You are not authorized to do that."))}

      {:error, reason} ->
        {:noreply, put_flash(socket, :error, reason)}
    end
  end

  def render(assigns) do
    ~H"""
    <div>
      <.card_title class="sm:col-span-6">
        {gettext("Check-in")}
      </.card_title>
      <p class="text-sm text-muted-foreground">
        {gettext(
          "Manage check-in for your event. You can either use the table to manually check in users, or scan the qr-code on their ticket. To scan, you need to allow the website to use your camera."
        )}
      </p>

      <.tabs :let={builder} default="table" id="tab" class="mt-4">
        <.tabs_list class="grid max-w-xl grid-cols-2">
          <.tabs_trigger builder={builder} value="table">{gettext("Table")}</.tabs_trigger>
          <.tabs_trigger builder={builder} value="scanner">{gettext("Scanner")}</.tabs_trigger>
        </.tabs_list>

        <.tabs_content value="table" class="mt-4">
          <div class="grid gap-4 sm:grid-cols-6">
            <.form
              for={%{}}
              id="check-in-search"
              phx-change="filter"
              class="relative flex flex-row flex-wrap items-center gap-2 sm:col-span-6"
            >
              <.ticket_type_picker
                id="ticket-types"
                batch_tree={@batch_tree}
                selected={@ticket_types}
              />
              <.leading_logo_input
                name="q"
                value={@params["q"]}
                type="text"
                phx-debounce="300"
                placeholder={gettext("Search")}
                class="max-w-xl flex-1"
              />
            </.form>

            <p
              id="attendee-count"
              data-count={@page.total_count}
              class="-mb-2 text-xs text-muted-foreground sm:col-span-6"
            >
              {ngettext("1 ticket", "%{formatted} tickets", @page.total_count,
                formatted: format_number(@page.total_count)
              )}
            </p>

            <.card class="sm:col-span-6">
              <li
                :if={@page.total_count == 0}
                class="inline-flex cursor-pointer items-center justify-between gap-x-2 p-4 first:rounded-t-xl last:rounded-b-xl sm:px-4 lg:px-6"
              >
                <.icon name="hero-ticket-mini" class="size-4" />
                <span class="text-sm">
                  {gettext("No tickets")}
                </span>
              </li>
              <ul
                id="tickets"
                role="list"
                phx-update="stream"
                class="divide-y divide-accent"
              >
                <.ticket_item :for={{id, ticket} <- @streams.tickets} ticket={ticket} id={id} />
              </ul>
            </.card>

            <.pagination
              id="check-in-pagination"
              class="sm:col-span-6"
              page={@page}
              path={~p"/admin/events/#{@event}/check-in"}
              params={@params}
            />
          </div>
        </.tabs_content>
        <.tabs_content value="scanner" class="mt-4">
          <.button
            id="start_scan"
            phx-click={JS.dispatch("start_scan", to: "#video") |> JS.hide(to: "#start_scan")}
          >
            {gettext("Start Scan")}
          </.button>
          <video id="video" phx-hook="Scanner" class="size-full rounded-xl"></video>
        </.tabs_content>

        <.sheet>
          <.sheet_content
            id="ticket-details"
            side="right"
            class="w-full"
            on_cancel={JS.push("clear_ticket")}
          >
            <div :if={!@ticket} class="">
              <h3 class="text-lg font-semibold text-foreground">{gettext("Ticket Details")}</h3>

              <dl class="mt-4 divide-y divide-accent border-y border-accent">
                <div :for={_ <- 1..6}>
                  <.skeleton class="my-3 h-10 w-full" />
                </div>
              </dl>
            </div>

            <div :if={@ticket}>
              <h3 class="text-lg font-semibold text-foreground">{gettext("Ticket Details")}</h3>

              <dl class="mt-4 divide-y divide-accent border-y border-accent">
                <.list_item name={gettext("Order name")}>
                  {@ticket.order.user.full_name}
                </.list_item>
                <.list_item name={gettext("Order email")}>
                  {@ticket.order.user.email}
                </.list_item>
                <.list_item name={gettext("Signed up at")}>
                  {time_to_string(@ticket.order.updated_at, format: :short)}
                </.list_item>
                <.list_item name={gettext("Checked in at")}>
                  <span :if={is_nil(@ticket.checked_in_at)}>
                    {gettext("Not checked in")}
                  </span>
                  <span>
                    {time_to_string(@ticket.checked_in_at, format: :short)}
                  </span>
                </.list_item>

                <.list_item name={gettext("Ticket type")}>{@ticket.ticket_type.name}</.list_item>
                <div
                  :if={!@ticket.form_response}
                  class="flex flex-row items-center px-4 py-5 sm:gap-4 sm:px-6"
                >
                  <%= if @anonymized do %>
                    <.icon name="hero-shield-check" class="text-muted-foreground" />
                    <dt id="answers-anonymized" class="text-sm text-muted-foreground">
                      {gettext("Answers anonymised on %{date}.",
                        date: time_to_string(Tiki.Forms.anonymization_date(@event))
                      )}
                    </dt>
                  <% else %>
                    <.icon name="hero-exclamation-triangle" class="text-destructive" />
                    <dt id="missing-details-warning" class="text-sm text-foreground">
                      {gettext("Attendee has not filled in the required ticket information")}
                    </dt>
                  <% end %>
                </div>

                <%= if @ticket.form_response do %>
                  <.list_item name={gettext("Attendee name")}>
                    {@ticket.form_response.attendee_name}
                  </.list_item>
                  <.list_item name={gettext("Attendee email")}>
                    {@ticket.form_response.attendee_email}
                  </.list_item>
                  <.list_item
                    :for={
                      row <- Tiki.Forms.answer_rows(@ticket.form_response, include_archived: true)
                    }
                    name={Tiki.Forms.Question.display_name(row.question)}
                  >
                    {Enum.join(row.values, ", ")}
                  </.list_item>
                <% end %>
              </dl>

              <.button
                type="submit"
                variant="outline"
                class="mt-4 w-full"
                phx-click={
                  JS.exec("phx-hide-sheet", to: "#ticket-details")
                  |> JS.push("clear_ticket")
                  |> JS.push("check_in", value: %{ticket_id: @ticket.id})
                }
              >
                {if @ticket.checked_in_at, do: gettext("Check out"), else: gettext("Check in")}
              </.button>
            </div>
          </.sheet_content>
        </.sheet>
      </.tabs>
    </div>
    """
  end

  # Check-ins from other devices or the scanner update the row if it's on this
  # page; others would otherwise be added to it, whatever the page or filter.
  def handle_info({:ticket_updated, ticket}, socket), do: {:noreply, update_row(socket, ticket)}

  defp update_row(socket, ticket) do
    if ticket.id in socket.assigns.shown,
      do: stream_insert(socket, :tickets, ticket),
      else: socket
  end

  attr :ticket, :map
  attr :id, :integer
  attr :rest, :global

  defp ticket_item(assigns) do
    ~H"""
    <li
      id={@id}
      class={[
        "relative flex cursor-pointer items-center justify-between gap-x-6 p-4 first:rounded-t-xl last:rounded-b-xl hover:bg-accent/50 sm:px-4 lg:px-6",
        @ticket.checked_in_at && "bg-success-background hover:bg-success-background/50"
      ]}
      phx-click={JS.push("check_in", value: %{ticket_id: @ticket.id})}
    >
      <div class="min-w-0">
        <div class="flex items-start gap-x-3">
          <.sheet_trigger
            :if={@ticket.name}
            target="ticket-details"
            class="text-sm/6 font-semibold text-foreground underline"
            click={JS.push("select_ticket", value: %{ticket_id: @ticket.id})}
          >
            {@ticket.name}
          </.sheet_trigger>
          <.badge variant="outline">
            <.icon name="hero-ticket-mini" class="mr-1 inline-block size-2 text-muted-foreground" />
            <span class="text-xs font-normal text-muted-foreground">
              {Localizer.localize(@ticket.ticket_type).name}
            </span>
          </.badge>
        </div>
      </div>
      <div>
        <.input type="checkbox" name="ticket_id" value={@ticket.id} checked={@ticket.checked_in_at} />
      </div>
    </li>
    """
  end

  defp list_item(assigns) do
    ~H"""
    <div class="px-4 py-5 sm:grid sm:grid-cols-3 sm:gap-4 sm:px-6">
      <dt class="text-sm font-medium text-muted-foreground">{@name}</dt>
      <dd class="mt-1 text-sm text-foreground sm:col-span-2 sm:mt-0">
        {render_slot(@inner_block)}
      </dd>
    </div>
    """
  end
end
