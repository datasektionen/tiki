defmodule TikiWeb.AdminLive.Attendees.Show do
  use TikiWeb, :live_view

  alias Tiki.Events
  alias Tiki.Orders
  alias Tiki.Localizer

  import TikiWeb.Component.Card
  import TikiWeb.Component.Badge
  import TikiWeb.Component.Dialog

  def mount(%{"event_id" => event_id, "ticket_id" => ticket_id}, _session, socket) do
    event =
      Events.get_event!(event_id)
      |> Localizer.localize()

    with :ok <- Tiki.Policy.authorize(:event_view, socket.assigns.current_user, event),
         ticket <- Orders.get_ticket!(ticket_id),
         order <- Orders.get_order!(ticket.order_id),
         true <- order.event_id == event.id do
      available_ticket_types =
        Tiki.Tickets.get_cached_available_ticket_types(event.id)
        |> Enum.map(fn tt -> {Localizer.localize(tt).name, tt.id} end)

      {:ok,
       assign(socket,
         event: event,
         anonymized: Tiki.Forms.anonymized?(event),
         ticket: ticket,
         order: order,
         available_ticket_types: available_ticket_types
       )
       |> assign_async(:payment_method, fn -> get_payment_method(order) end)}
    else
      _ ->
        {:ok,
         socket
         |> put_flash(:error, gettext("You are not authorized to do that."))
         |> redirect(to: ~p"/admin")}
    end
  end

  # The attendee list's params (search, filters, page) come along, so going back
  # shows the same list.
  def handle_params(params, _uri, socket) do
    %{event: event, ticket: ticket} = socket.assigns
    list_params = params |> Map.drop(["event_id", "ticket_id"]) |> list_url_params()

    {:noreply,
     socket
     |> assign(list_params: list_params)
     |> assign_breadcrumbs([
       {"Dashboard", ~p"/admin/"},
       {"Events", ~p"/admin/events"},
       {event.name, ~p"/admin/events/#{event.id}"},
       {"Attendees", ~p"/admin/events/#{event.id}/attendees?#{list_params}"},
       {ticket.order.user.full_name || "No Name",
        ~p"/admin/events/#{event.id}/attendees/#{ticket.id}?#{list_params}"}
     ])}
  end

  def handle_event("change_ticket_type", %{"ticket_type_id" => ""}, socket) do
    {:noreply,
     socket
     |> put_flash(:error, gettext("Please select a ticket type"))}
  end

  def handle_event("change_ticket_type", %{"ticket_type_id" => ticket_type_id}, socket) do
    case Orders.change_ticket_type(
           socket.assigns.current_scope,
           socket.assigns.ticket.id,
           ticket_type_id
         ) do
      {:ok, updated_ticket} ->
        available_ticket_types =
          Tiki.Tickets.get_cached_available_ticket_types(socket.assigns.event.id)
          |> Enum.map(fn tt -> {Localizer.localize(tt).name, tt.id} end)

        {:noreply,
         socket
         |> assign(
           ticket: updated_ticket,
           order: Orders.get_order!(updated_ticket.order_id),
           available_ticket_types: available_ticket_types
         )
         |> put_flash(:info, gettext("Ticket type changed successfully"))
         |> push_event("js-exec", %{to: "#change-ticket-type-dialog", attr: "data-cancel"})}

      {:error, :unauthorized} ->
        {:noreply,
         socket
         |> put_flash(:error, gettext("You are not authorized to do that."))}

      {:error, reason} when is_binary(reason) ->
        {:noreply,
         socket
         |> put_flash(:error, reason)}

      {:error, _} ->
        {:noreply,
         socket
         |> put_flash(:error, gettext("Failed to change ticket type"))}
    end
  end

  def render(assigns) do
    ~H"""
    <div class="flex flex-col gap-4">
      <%!-- Ticket information --%>

      <.information_card
        :if={!@ticket.form_response}
        name={gettext("Ticket")}
        description={gettext("Information about ticket.")}
      >
        <:item name={gettext("Signed up at")}>
          {time_to_string(@ticket.order.updated_at, format: :short)}
        </:item>
        <:item name={gettext("Checked in at")}>
          <span :if={is_nil(@ticket.checked_in_at)}>
            {gettext("Not checked in")}
          </span>
          <span>
            {time_to_string(@ticket.checked_in_at, format: :short)}
          </span>
        </:item>
        <:item name={gettext("Ticket type")}>
          <div class="flex items-center gap-2">
            <span>{@ticket.ticket_type.name}</span>
            <.button
              variant="outline"
              size="sm"
              phx-click={show_modal("change-ticket-type-dialog")}
              type="button"
            >
              {gettext("Change")}
            </.button>
          </div>
        </:item>

        <:actions>
          <.link navigate={~p"/tickets/#{@ticket}"}>
            <.button variant="link">{gettext("View ticket")}</.button>
          </.link>
        </:actions>

        <div class="flex flex-row items-center px-4 py-5 sm:gap-4 sm:px-6">
          <%= if @anonymized do %>
            <.icon name="hero-shield-check" class="text-muted-foreground" />
            <dt id="answers-anonymized" class="text-muted-foreground text-sm">
              {gettext("Answers anonymised on %{date}.",
                date: time_to_string(Tiki.Forms.anonymization_date(@event))
              )}
            </dt>
          <% else %>
            <.icon name="hero-exclamation-triangle" class="text-destructive" />
            <dt id="missing-details-warning" class="text-foreground text-sm">
              {gettext("Attendee has not filled in the required ticket information")}
            </dt>
          <% end %>
        </div>
      </.information_card>
      <.information_card
        :if={@ticket.form_response}
        name={gettext("Ticket")}
        description={gettext("Information about ticket.")}
      >
        <:actions>
          <.link navigate={~p"/tickets/#{@ticket}"}>
            <.button variant="link">{gettext("View ticket")}</.button>
          </.link>
        </:actions>
        <:item name={gettext("Signed up at")}>
          {time_to_string(@ticket.order.updated_at, format: :short)}
        </:item>
        <:item name={gettext("Checked in at")}>
          <span :if={is_nil(@ticket.checked_in_at)}>
            {gettext("Not checked in")}
          </span>
          <span>
            {time_to_string(@ticket.checked_in_at, format: :short)}
          </span>
        </:item>
        <:item name={gettext("Ticket type")}>
          <div class="flex items-center justify-between gap-3">
            <span>{@ticket.ticket_type.name}</span>
            <span
              variant="link"
              class="text-muted-foreground flex items-center gap-x-1.5 p-0 hover:text-foreground hover:cursor-pointer hover:underline"
              phx-click={show_modal("change-ticket-type-dialog")}
            >
              <.icon name="hero-pencil" class="size-3" />
              {gettext("Change")}
            </span>
          </div>
        </:item>
        <:item name={gettext("Attendee name")}>{@ticket.form_response.attendee_name}</:item>
        <:item name={gettext("Attendee email")}>{@ticket.form_response.attendee_email}</:item>
        <:item
          :for={row <- Tiki.Forms.answer_rows(@ticket.form_response, include_archived: true)}
          name={Tiki.Forms.Question.display_name(row.question)}
        >
          {Enum.join(row.values, ", ")}
        </:item>
      </.information_card>

      <%!-- Order information --%>
      <.information_card name={gettext("Order")} description={gettext("Information about order.")}>
        <:item name={gettext("Order number")}>
          <.link navigate={~p"/admin/events/#{@event.id}/orders/#{@order.id}"}>
            <.button variant="link" class="h-auto p-0">
              {@order.id}
            </.button>
          </.link>
        </:item>
        <:item name={gettext("Name")}>{@order.user.full_name}</:item>
        <:item name={gettext("Email")}>{@order.user.email}</:item>
        <:item name={gettext("Price")}>{"#{@order.price} SEK"}</:item>
        <:item name={gettext("Tickets")}>
          <span :for={tt <- @order.tickets} class="text-foreground">
            <.link navigate={~p"/admin/events/#{@event.id}/attendees/#{tt.id}?#{@list_params}"}>
              <.badge variant="outline">
                <.icon name="hero-ticket-mini" class="mr-1 inline-block h-2 w-2" />
                {Localizer.localize(tt.ticket_type).name}
              </.badge>
            </.link>
          </span>
        </:item>

        <.payment_details order={@order} payment_method={@payment_method} />
      </.information_card>

      <.dialog id="change-ticket-type-dialog">
        <.dialog_header>
          <.dialog_title>{gettext("Change Ticket Type")}</.dialog_title>
          <.dialog_description>
            {gettext("Select a new ticket type for this ticket.")}
          </.dialog_description>
        </.dialog_header>

        <.form for={%{}} phx-submit="change_ticket_type" id="change-ticket-type-form">
          <div class="grid gap-4 py-4">
            <div class="grid gap-2">
              <.label for="ticket_type_id">{gettext("New Ticket Type")}</.label>
              <.input
                type="select"
                name="ticket_type_id"
                id="ticket_type_id"
                required
                options={@available_ticket_types}
                value={@ticket.ticket_type_id}
              />
            </div>
          </div>

          <.dialog_footer>
            <.button
              type="button"
              variant="outline"
              phx-click={hide_modal("change-ticket-type-dialog")}
            >
              {gettext("Cancel")}
            </.button>
            <.button type="submit">{gettext("Change Ticket Type")}</.button>
          </.dialog_footer>
        </.form>
      </.dialog>
    </div>
    """
  end

  attr :name, :string
  attr :description, :string

  slot :item, required: true do
    attr :name, :string, required: true
  end

  slot :actions

  defp information_card(assigns) do
    ~H"""
    <.card>
      <.card_header class="flex flex-row">
        <div class="space-y-1.5">
          <.card_title>{@name}</.card_title>
          <.card_description>{@description}</.card_description>
        </div>

        <div class="ml-auto flex-none">{render_slot(@actions)}</div>
      </.card_header>

      <div class="divide-accent border-accent divide-y border-t">
        <dl class="divide-accent divide-y">
          <div :for={item <- @item} class="px-4 py-5 sm:grid sm:grid-cols-3 sm:gap-4 sm:px-6">
            <dt class="text-muted-foreground text-sm font-medium">{item.name}</dt>
            <dd class="text-foreground mt-1 text-sm sm:col-span-2 sm:mt-0">
              {render_slot(item)}
            </dd>
          </div>
        </dl>
        {render_slot(@inner_block)}
      </div>
    </.card>
    """
  end

  defp payment_details(%{order: %{stripe_checkout: stripe_checkout}} = assigns)
       when not is_nil(stripe_checkout) do
    ~H"""
    <div class="px-4 py-5 sm:grid sm:grid-cols-3 sm:gap-4 sm:px-6">
      <dt class="text-muted-foreground text-sm font-medium">{gettext("Payment method")}</dt>
      <dd class="text-foreground mt-1 text-sm sm:col-span-2 sm:mt-0">
        Stripe
      </dd>
    </div>
    <div class="px-4 py-5 sm:grid sm:grid-cols-3 sm:gap-4 sm:px-6">
      <dt class="text-muted-foreground text-sm font-medium">
        {gettext("Stripe payment reference")}
      </dt>

      <dd class="text-foreground mt-1 text-sm sm:col-span-2 sm:mt-0">
        {@order.stripe_checkout.payment_intent_id}
      </dd>
    </div>
    <div class="px-4 py-5 sm:grid sm:grid-cols-3 sm:gap-4 sm:px-6">
      <dt class="text-muted-foreground text-sm font-medium">{gettext("Card details")}</dt>
      <.async_result :let={payment_method} assign={@payment_method}>
        <:loading>
          <span class="text-foreground text-sm">{gettext("Loading...")}</span>
        </:loading>
        <:failed :let={_failure}>
          <span class="text-foreground text-sm">
            {gettext("There was an error loading the payment method")}
          </span>
        </:failed>

        <dd class="text-foreground mt-1 flex flex-row items-center gap-x-2 text-sm sm:col-span-2 sm:mt-0">
          <.payment_method_logo name={"paymentlogo-#{payment_method.card.brand}"} class="h-5" />
          <p class="sr-only">
            {payment_method.card.brand}
          </p>
          <p class="text-foreground">
            <span aria-hidden="true">••••</span> <span>{payment_method.card.last4}</span>
          </p>
        </dd>
      </.async_result>
    </div>
    """
  end

  defp payment_details(%{order: %{swish_checkout: swish_checkout}} = assigns)
       when not is_nil(swish_checkout) do
    ~H"""
    <div class="px-4 py-5 sm:grid sm:grid-cols-3 sm:gap-4 sm:px-6">
      <dt class="text-muted-foreground text-sm font-medium">{gettext("Payment method")}</dt>
      <dd class="text-foreground mt-1 text-sm sm:col-span-2 sm:mt-0">
        Swish
      </dd>
    </div>
    <div class="px-4 py-5 sm:grid sm:grid-cols-3 sm:gap-4 sm:px-6">
      <dt class="text-muted-foreground text-sm font-medium">
        {gettext("Swish payment reference")}
      </dt>
      <dd class="text-foreground mt-1 text-sm sm:col-span-2 sm:mt-0">
        {@order.swish_checkout.swish_id}
      </dd>
    </div>
    <div class="px-4 py-5 sm:grid sm:grid-cols-3 sm:gap-4 sm:px-6">
      <dt class="text-muted-foreground text-sm font-medium">{gettext("Swish number")}</dt>
      <.async_result :let={payment_method} assign={@payment_method}>
        <:loading>
          <span class="text-foreground text-sm">{gettext("Loading...")}</span>
        </:loading>
        <:failed :let={_failure}>
          <span class="text-foreground text-sm">
            {gettext("There was an error loading the payment method")}
          </span>
        </:failed>

        <dd class="text-foreground mt-1 flex flex-row items-center gap-x-2 text-sm sm:col-span-2 sm:mt-0">
          <.payment_method_logo name="paymentlogo-swish" class="h-5" />

          <p class="text-foreground">
            <span>+{payment_method["payerAlias"]}</span>
          </p>
        </dd>
      </.async_result>
    </div>
    """
  end

  defp payment_details(%{order: %{price: 0}} = assigns) do
    ~H"""
    <div class="px-4 py-5 sm:grid sm:grid-cols-3 sm:gap-4 sm:px-6">
      <dt class="text-muted-foreground text-sm font-medium">{gettext("Payment method")}</dt>
      <dd class="text-foreground mt-1 text-sm sm:col-span-2 sm:mt-0">
        {gettext("Free")}
      </dd>
    </div>
    """
  end

  defp get_payment_method(order) do
    payment_method =
      cond do
        order.stripe_checkout && order.stripe_checkout.payment_method_id ->
          Tiki.Checkouts.retrieve_stripe_payment_method(order.stripe_checkout.payment_method_id)

        order.swish_checkout ->
          Tiki.Checkouts.get_swish_payment_request(order.swish_checkout.swish_id)

        true ->
          {:error, "no saved payment method"}
      end

    case payment_method do
      {:ok, payment_method} -> {:ok, %{payment_method: payment_method}}
      {:error, error} -> {:error, error}
    end
  end
end
