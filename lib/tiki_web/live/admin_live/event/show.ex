defmodule TikiWeb.AdminLive.Event.Show do
  use TikiWeb, :live_view

  alias Tiki.Events
  alias Tiki.Orders
  alias Tiki.Presence
  alias Tiki.Localizer

  import TikiWeb.Component.Badge
  import TikiWeb.Component.Card
  import TikiWeb.Component.Copy
  import TikiWeb.Component.DropdownMenu
  import TikiWeb.Component.Menu

  @impl Phoenix.LiveView
  def mount(%{"event_id" => event_id}, _session, socket) do
    event =
      Events.get_event!(event_id, preload_ticket_types: true)
      |> Localizer.localize()

    with :ok <- Tiki.Policy.authorize(:event_view, socket.assigns.current_user, event) do
      initial_count = Presence.list("presence:event:#{event_id}") |> map_size
      TikiWeb.Endpoint.subscribe("presence:event:#{event_id}")

      if connected?(socket), do: Orders.subscribe(event_id, :purchases)

      stats = Events.get_event_stats!(event_id)

      {:ok, assign(socket, event: event, online_count: initial_count, stats: stats)}
    else
      {:error, :unauthorized} ->
        {:ok,
         socket
         |> put_flash(:error, gettext("You are not authorized to do that."))
         |> redirect(to: ~p"/admin")}
    end
  end

  @impl Phoenix.LiveView
  def handle_info(
        %{event: "presence_diff", payload: %{joins: joins, leaves: leaves}},
        %{assigns: %{online_count: count}} = socket
      ) do
    online_count = count + map_size(joins) - map_size(leaves)
    {:noreply, assign(socket, :online_count, online_count)}
  end

  def handle_info({:order_confirmed, order}, socket) do
    tickets_in_order = Enum.map(order.tickets, fn ticket -> Map.put(ticket, :order, order) end)

    {:noreply, stream(socket, :recent_tickets, tickets_in_order, at: 0, limit: 10)}
  end

  # The spec as the download has it: from the event as stored, not localized.
  @impl Phoenix.LiveView
  def handle_event("copy_spec", _params, socket) do
    event = Events.get_event!(socket.assigns.event.id)

    case Tiki.EventSpecs.export(socket.assigns.current_scope, event) do
      {:ok, spec} -> {:reply, %{text: Tiki.EventSpecs.to_json(spec)}, socket}
      {:error, :unauthorized} -> {:reply, %{}, socket}
    end
  end

  @impl Phoenix.LiveView
  def handle_params(params, _, socket) do
    %{entries: recent_tickets} =
      Orders.list_attendees(socket.assigns.current_scope, socket.assigns.event, %{},
        page_size: 10
      )

    {:noreply,
     socket
     |> apply_action(socket.assigns.live_action, params)
     |> stream(:recent_tickets, recent_tickets)}
  end

  def apply_action(socket, :show, _params) do
    assign(socket, :page_title, socket.assigns.event.name)
    |> assign_breadcrumbs([
      {"Dashboard", ~p"/admin"},
      {"Events", ~p"/admin/events"},
      {socket.assigns.event.name, ~p"/admin/events/#{socket.assigns.event.id}"}
    ])
  end

  @impl Phoenix.LiveView
  def render(assigns) do
    ~H"""
    <.header>
      {@event.name}
      <.badge
        :if={@event.is_hidden}
        variant="secondary"
        id="event-hidden-badge"
        class="ml-2 align-middle"
      >
        {gettext("Hidden")}
      </.badge>
      <:subtitle>
        <span>
          {time_to_string(@event.start_time, format: :long) |> String.capitalize()}
        </span>·
        <span>
          {@event.location}
        </span>
      </:subtitle>
      <:actions>
        <.button variant="link" navigate={~p"/events/#{@event}"}>
          {gettext("View event page")}
        </.button>
        <.button
          variant="secondary"
          navigate={~p"/admin/events/#{@event}/edit"}
          class="hidden lg:inline-block"
        >
          {gettext("Edit event")}
        </.button>
        <.dropdown_menu id="event-actions">
          <.dropdown_menu_trigger>
            <.button
              variant="outline"
              size="icon"
              class="inline-block"
              aria-label={gettext("More actions")}
            >
              <.icon name="hero-ellipsis-horizontal" class="size-4" />
            </.button>
          </.dropdown_menu_trigger>
          <.dropdown_menu_content align="end">
            <.menu class="w-48">
              <.link navigate={~p"/admin/events/#{@event}/edit"} class="lg:hidden">
                <.menu_item>
                  <.icon name="hero-pencil-square" class="mr-2 size-4" />{gettext("Edit event")}
                </.menu_item>
              </.link>
              <.link id="duplicate-event" navigate={~p"/admin/events/#{@event}/duplicate"}>
                <.menu_item>
                  <.icon name="hero-document-duplicate" class="mr-2 size-4" />
                  {gettext("Duplicate")}
                </.menu_item>
              </.link>
              <.copy_button id="copy-event-spec" event="copy_spec" class="w-full text-left">
                <.menu_item>
                  <.icon name="hero-clipboard-document" class="mr-2 size-4" />
                  <.copy_label>{gettext("Copy spec")}</.copy_label>
                </.menu_item>
              </.copy_button>
              <.link
                id="export-event-spec"
                href={~p"/admin/events/#{@event}/spec/export"}
                target="_blank"
              >
                <.menu_item>
                  <.icon name="hero-arrow-up-tray" class="mr-2 size-4" />
                  {gettext("Export spec")}
                </.menu_item>
              </.link>
            </.menu>
          </.dropdown_menu_content>
        </.dropdown_menu>
      </:actions>
    </.header>
    <div class="flex flex-col gap-8">
      <div class="grid gap-8 lg:grid-cols-3">
        <.card>
          <.card_header class="flex flex-row items-center justify-between space-y-0 pb-2">
            <.card_title class="text-sm/6 font-medium">
              {gettext("Tickets sold")}
            </.card_title>
            <.icon name="hero-ticket" class="size-4 text-muted-foreground" />
          </.card_header>
          <.card_content>
            <div class="text-2xl font-bold">
              {@stats.tickets_sold}
            </div>
          </.card_content>
        </.card>
        <.card>
          <.card_header class="flex flex-row items-center justify-between space-y-0 pb-2">
            <.card_title class="text-sm/6 font-medium">
              {gettext("Total sales")}
            </.card_title>
            <.icon name="hero-ticket" class="size-4 text-muted-foreground" />
          </.card_header>
          <.card_content>
            <div class="text-2xl font-bold">
              {format_sek(@stats.total_sales)}
            </div>
          </.card_content>
        </.card>
        <.card>
          <.card_header class="flex flex-row items-center justify-between space-y-0 pb-2">
            <.card_title class="text-sm/6 font-medium">
              {gettext("Current visitors")}
            </.card_title>
            <.icon name="hero-user-group" class="size-4 text-muted-foreground" />
          </.card_header>
          <.card_content>
            <div class="text-2xl font-bold">
              {@online_count}
            </div>
          </.card_content>
        </.card>
      </div>
      <.setup_checklist :if={Decimal.eq?(@stats.tickets_sold, 0)} event={@event} />
      <div class="grid gap-4 xl:grid-cols-7">
        <.card class="xl:col-span-7">
          <.card_header>
            <.card_title>
              {gettext("Recent orders")}
            </.card_title>
          </.card_header>
          <.card_content>
            <.table
              id="recent_orders"
              rows={@streams.recent_tickets}
              row_click={
                fn {_id, ticket} ->
                  JS.navigate(~p"/admin/events/#{@event}/attendees/#{ticket}")
                end
              }
            >
              <:col :let={{_id, ticket}} label={gettext("Name")}>
                {ticket.order.user.full_name}
              </:col>
              <:col :let={{_id, ticket}} label={gettext("Date")}>
                {Calendar.strftime(ticket.inserted_at, "%Y-%m-%d")}
              </:col>
            </.table>
          </.card_content>
        </.card>
      </div>
    </div>
    """
  end

  attr :event, :map, required: true

  defp setup_checklist(assigns) do
    has_batch? = assigns.event.ticket_batches != []

    assigns =
      assign(assigns,
        steps: [
          {"batch", has_batch?, gettext("Create ticket batches"),
           ~p"/admin/events/#{assigns.event}/tickets/batches/new"},
          {"ticket-type", has_ticket_types?(assigns.event), gettext("Create ticket types"),
           ~p"/admin/events/#{assigns.event}/tickets/types/new"}
        ],
        releases?: FunWithFlags.enabled?(:releases, for: assigns.event)
      )

    ~H"""
    <.card id="setup-checklist">
      <.card_header>
        <.card_title>{gettext("Get started with your event")}</.card_title>
        <.card_description>
          <%= if Enum.all?(@steps, fn {_, done, _, _} -> done end) do %>
            {gettext("You're ready to sell tickets. Optional extras below.")}
          <% else %>
            {gettext("Add at least one batch and ticket type to start selling tickets.")}
          <% end %>
        </.card_description>
      </.card_header>
      <.card_content class="flex flex-col gap-6">
        <ol class="flex flex-col gap-2">
          <li
            :for={{{id, done, label, to}, index} <- Enum.with_index(@steps, 1)}
            id={"setup-step-#{id}"}
            data-done={to_string(done)}
          >
            <.link
              navigate={to}
              class="flex items-center gap-3 rounded-md border px-3 py-2 text-sm hover:bg-accent"
            >
              <span
                :if={!done}
                aria-hidden="true"
                class="flex size-6 items-center justify-center rounded-full border text-xs font-medium text-muted-foreground"
              >
                {index}
              </span>
              <.icon :if={done} name="hero-check-circle-solid" class="size-6 text-success" />
              <span class={["grow font-medium", done && "text-muted-foreground"]}>{label}</span>
              <.icon :if={!done} name="hero-arrow-right" class="size-4 text-muted-foreground" />
            </.link>
          </li>
        </ol>

        <div class="flex flex-col gap-2">
          <span class="text-sm font-medium text-muted-foreground">
            {gettext("Optional")}
          </span>
          <div class="flex flex-wrap gap-2">
            <.button size="sm" variant="outline" navigate={~p"/admin/events/#{@event}/forms"}>
              {gettext("Set up signup forms")}
            </.button>
            <.button size="sm" variant="outline" navigate={~p"/admin/events/#{@event}/promo-codes"}>
              {gettext("Set up promo codes for hidden ticket types")}
            </.button>
            <.button
              :if={@releases?}
              size="sm"
              variant="outline"
              navigate={~p"/admin/events/#{@event}/releases"}
            >
              {gettext("Set up releases")}
            </.button>
            <.button size="sm" variant="outline" navigate={~p"/admin/events/#{@event}/edit"}>
              {gettext("Change event visibility")}
            </.button>
          </div>
        </div>
      </.card_content>
    </.card>
    """
  end

  defp has_ticket_types?(event), do: Enum.any?(event.ticket_batches, &(&1.ticket_types != []))
end
