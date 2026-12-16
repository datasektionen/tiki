defmodule TikiWeb.AdminLive.Attendees.Index do
  use TikiWeb, :live_view

  alias Tiki.Events
  alias Tiki.Orders
  alias Tiki.Localizer
  alias Tiki.Tickets

  import TikiWeb.Component.Card
  import TikiWeb.Component.Badge
  import TikiWeb.Component.TicketTypePicker

  @page_size 50

  def render(assigns) do
    ~H"""
    <div class="grid gap-4 sm:grid-cols-6">
      <.card_title class="sm:col-span-6">
        {gettext("Sold tickets")}
      </.card_title>

      <.form
        for={%{}}
        id="attendee-search"
        phx-change="filter"
        class="flex flex-row flex-wrap items-center gap-2 sm:col-span-6"
      >
        <.ticket_type_picker id="ticket-types" batch_tree={@batch_tree} selected={@ticket_types} />
        <.leading_logo_input
          name="q"
          value={@params["q"]}
          type="text"
          phx-debounce="300"
          placeholder={gettext("Search")}
          class="max-w-xl flex-1"
        />
      </.form>

      <div class="min-w-0 sm:col-span-6">
        <div class="mb-2 flex items-center justify-between gap-2 text-xs">
          <p id="attendee-count" data-count={@page.total_count} class="text-muted-foreground">
            {ngettext("1 ticket", "%{formatted} tickets", @page.total_count,
              formatted: format_number(@page.total_count)
            )}
          </p>
          <button
            :if={@new_tickets > 0}
            type="button"
            id="show-new-tickets"
            phx-click="show_new"
            class="text-foreground inline-flex items-center gap-1 font-medium hover:underline"
          >
            <.icon name="hero-arrow-path-mini" class="size-3.5" />
            {ngettext("Show 1 new ticket", "Show %{count} new tickets", @new_tickets)}
          </button>
        </div>

        <.card>
          <ul id="tickets" phx-update="stream" role="list" class="divide-accent divide-y">
            <.ticket_item
              :for={{id, ticket} <- @streams.tickets}
              ticket={ticket}
              id={id}
              params={@params}
              anonymized={@anonymized}
            />
          </ul>
        </.card>
      </div>

      <.pagination
        id="attendees-pagination"
        class="sm:col-span-6"
        page={@page}
        path={~p"/admin/events/#{@event}/attendees"}
        params={@params}
      />
    </div>
    """
  end

  def mount(%{"event_id" => event_id}, _sesison, socket) do
    event =
      Events.get_event!(event_id)
      |> Localizer.localize()

    with :ok <- Tiki.Policy.authorize(:event_view, socket.assigns.current_user, event) do
      if connected?(socket), do: Orders.subscribe(event_id, :purchases)

      {:ok,
       socket
       |> assign(event: event)
       |> assign(anonymized: Tiki.Forms.anonymized?(event))
       |> assign(batch_tree: Tickets.list_batch_tree(event.id))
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
  def handle_params(params, _url, socket) do
    params = params |> Map.delete("event_id") |> list_url_params()

    {:noreply,
     socket
     |> assign(params: params, ticket_types: Orders.ticket_type_ids(params["ticket_type"]))
     |> load_attendees()}
  end

  defp load_attendees(socket) do
    %{current_scope: scope, event: event, params: params} = socket.assigns
    page = Orders.list_attendees(scope, event, params, page_size: @page_size)

    socket
    |> assign(new_tickets: 0)
    |> stream_page(:tickets, page)
  end

  # a new search or filter starts on the first page
  def handle_event("filter", params, socket) do
    params = params |> list_url_params() |> Map.delete("page")

    {:noreply,
     push_patch(socket, to: ~p"/admin/events/#{socket.assigns.event}/attendees?#{params}")}
  end

  def handle_event("show_new", _params, socket), do: {:noreply, load_attendees(socket)}

  # New purchases don't move the list while someone reads it: they add up on a
  # button that reloads the page in place, like GitHub and Twitter.
  def handle_info({:order_confirmed, order}, socket),
    do: {:noreply, update(socket, :new_tickets, &(&1 + length(order.tickets)))}

  attr :id, :any
  attr :ticket, :map
  attr :params, :map, default: %{}
  attr :anonymized, :boolean, default: false
  attr :rest, :global

  defp ticket_item(assigns) do
    ~H"""
    <li
      id={@id}
      class="relative flex items-center justify-between gap-x-6 px-2 py-4 first:rounded-t-xl last:rounded-b-xl hover:bg-accent/50 sm:px-4 lg:px-6"
    >
      <div class="min-w-0">
        <div class="flex items-start gap-x-3">
          <.link navigate={
            ~p"/admin/events/#{@ticket.order.event_id}/attendees/#{@ticket}?#{@params}"
          }>
            <span class="absolute inset-x-0 -top-px bottom-0"></span>
            <p :if={@ticket.name} class="text-foreground text-sm font-semibold leading-6">
              {@ticket.name}
            </p>
          </.link>
          <.badge variant="outline">
            <.icon name="hero-ticket-mini" class="size-2 mr-1 inline-block" />
            <span class="text-xs">{Localizer.localize(@ticket.ticket_type).name}</span>
          </.badge>
          <.badge
            :if={!@ticket.form_response and not @anonymized}
            id={"missing-details-#{@ticket.id}"}
            variant="warning"
          >
            <.icon name="hero-exclamation-triangle" class="size-3 mr-1" />
            <span>{gettext("Has not filled in ticket information")}</span>
          </.badge>
        </div>
        <div class="text-muted-foreground mt-1 flex items-center gap-x-2 text-xs leading-5">
          <p class="truncate">{@ticket.email}</p>
          <svg viewBox="0 0 2 2" class="h-0.5 w-0.5 fill-current">
            <circle cx="1" cy="1" r="1" />
          </svg>
          <p class="whitespace-nowrap">
            {gettext("Purchased")}
            <time datetime="2023-03-17T00:00Z">
              {Calendar.strftime(@ticket.order.updated_at, "%b %d %H:%M")}
            </time>
          </p>
        </div>
      </div>
      <div class="flex flex-none items-center gap-x-4"></div>
      <svg
        class="text-muted-foreground h-5 w-5 flex-none"
        viewBox="0 0 20 20"
        fill="currentColor"
        aria-hidden="true"
      >
        <path
          fill-rule="evenodd"
          d="M7.21 14.77a.75.75 0 01.02-1.06L11.168 10 7.23 6.29a.75.75 0 111.04-1.08l4.5 4.25a.75.75 0 010 1.08l-4.5 4.25a.75.75 0 01-1.06-.02z"
          clip-rule="evenodd"
        />
      </svg>
    </li>
    """
  end
end
