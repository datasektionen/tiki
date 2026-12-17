defmodule TikiWeb.AdminLive.Attendees.TicketComponent do
  @moduledoc """
  The details of one ticket, its order and payment, in the attendee list's side
  sheet. Changing the ticket type sends `{__MODULE__, {:updated, ticket}}` to the
  list.
  """
  use TikiWeb, :live_component

  alias Tiki.Orders
  alias Tiki.Localizer

  import TikiWeb.Component.Badge
  import TikiWeb.Component.Dialog

  @impl true
  def update(%{ticket_id: ticket_id} = assigns, socket) do
    socket = assign(socket, Map.drop(assigns, [:ticket_id]))

    if socket.assigns[:ticket] && socket.assigns.ticket.id == ticket_id do
      {:ok, socket}
    else
      {:ok, load_ticket(socket, ticket_id)}
    end
  end

  defp load_ticket(socket, ticket_id) do
    ticket = Orders.get_ticket!(ticket_id)
    order = Orders.get_order!(ticket.order_id)

    if order.event_id != socket.assigns.event.id,
      do: raise(Ecto.NoResultsError, queryable: Orders.Ticket)

    socket
    |> assign(
      ticket: ticket,
      order: order,
      available_ticket_types: available_ticket_types(order.event_id)
    )
    |> assign_async(:payment_method, fn -> get_payment_method(order) end)
  end

  defp available_ticket_types(event_id) do
    Tiki.Tickets.get_cached_available_ticket_types(event_id)
    |> Enum.map(fn tt -> {Localizer.localize(tt).name, tt.id} end)
  end

  @impl true
  def handle_event("change_ticket_type", %{"ticket_type_id" => ""}, socket) do
    {:noreply, put_flash(socket, :error, gettext("Please select a ticket type"))}
  end

  def handle_event("change_ticket_type", %{"ticket_type_id" => ticket_type_id}, socket) do
    case Orders.change_ticket_type(
           socket.assigns.current_scope,
           socket.assigns.ticket.id,
           ticket_type_id
         ) do
      {:ok, ticket} ->
        send(self(), {__MODULE__, {:updated, ticket}})

        {:noreply,
         socket
         |> assign(
           ticket: ticket,
           order: Orders.get_order!(ticket.order_id),
           available_ticket_types: available_ticket_types(socket.assigns.event.id)
         )
         |> put_flash(:info, gettext("Ticket type changed successfully"))
         |> push_event("js-exec", %{to: "#change-ticket-type-dialog", attr: "data-cancel"})}

      {:error, :unauthorized} ->
        {:noreply, put_flash(socket, :error, gettext("You are not authorized to do that."))}

      {:error, reason} when is_binary(reason) ->
        {:noreply, put_flash(socket, :error, reason)}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, gettext("Failed to change ticket type"))}
    end
  end

  # Links look like links: underlined, also before hovering.
  @link_class "underline decoration-muted-foreground/40 underline-offset-4 hover:decoration-foreground"

  @impl true
  def render(assigns) do
    assigns = assign(assigns, link_class: @link_class)

    ~H"""
    <div class="flex flex-col gap-8">
      <header class="pr-8">
        <h2 class="text-lg font-semibold text-foreground">
          {(@ticket.form_response && @ticket.form_response.attendee_name) ||
            @order.user.full_name}
        </h2>
        <p class="text-sm text-muted-foreground">
          {(@ticket.form_response && @ticket.form_response.attendee_email) || @order.user.email}
        </p>
      </header>

      <.section title={gettext("Ticket")}>
        <:action>
          <a
            href={~p"/tickets/#{@ticket}"}
            target="_blank"
            class="inline-flex items-center gap-1 text-sm text-muted-foreground hover:text-foreground hover:underline"
          >
            {gettext("View ticket")}
            <.icon name="hero-arrow-top-right-on-square-mini" class="size-4" />
          </a>
        </:action>
        <.field name={gettext("Ticket type")}>
          <div class="flex items-center justify-between gap-3">
            <.link
              patch={
                ~p"/admin/events/#{@event.id}/attendees?#{%{ticket_type: @ticket.ticket_type_id}}"
              }
              title={gettext("Show all tickets of this type")}
              class={@link_class}
            >
              {Localizer.localize(@ticket.ticket_type).name}
            </.link>
            <button
              type="button"
              class="inline-flex items-center gap-x-1.5 text-muted-foreground hover:text-foreground hover:underline"
              phx-click={show_modal("change-ticket-type-dialog")}
            >
              <.icon name="hero-pencil" class="size-3" />
              {gettext("Change")}
            </button>
          </div>
        </.field>
        <.field name={gettext("Checked in")}>
          <span :if={@ticket.checked_in_at} class="inline-flex items-center gap-1.5 text-success">
            <.icon name="hero-check-circle-mini" class="size-4" />
            {time_to_string(@ticket.checked_in_at, format: :short)}
          </span>
          <span :if={!@ticket.checked_in_at} class="text-muted-foreground">
            {gettext("Not checked in")}
          </span>
        </.field>
        <div :if={!@ticket.form_response} class="flex items-center gap-3 py-3.5 text-sm">
          <%= if @anonymized do %>
            <.icon name="hero-shield-check" class="size-5 text-muted-foreground" />
            <span id="answers-anonymized" class="text-muted-foreground">
              {gettext("Answers anonymised on %{date}.",
                date: time_to_string(Tiki.Forms.anonymization_date(@event))
              )}
            </span>
          <% else %>
            <.icon name="hero-exclamation-triangle" class="size-5 text-destructive" />
            <span id="missing-details-warning" class="text-foreground">
              {gettext("Attendee has not filled in the required ticket information")}
            </span>
          <% end %>
        </div>
      </.section>

      <.section :if={@ticket.form_response} title={gettext("Answers")}>
        <.field name={gettext("Attendee name")}>{@ticket.form_response.attendee_name}</.field>
        <.field name={gettext("Attendee email")}>
          <a href={"mailto:#{@ticket.form_response.attendee_email}"} class={@link_class}>
            {@ticket.form_response.attendee_email}
          </a>
        </.field>
        <.field
          :for={row <- Tiki.Forms.answer_rows(@ticket.form_response, include_archived: true)}
          name={Tiki.Forms.Question.display_name(row.question)}
        >
          {Enum.join(row.values, ", ")}
        </.field>
      </.section>

      <.section title={gettext("Order")}>
        <.field name={gettext("Order number")}>
          <.link
            navigate={~p"/admin/events/#{@event.id}/orders/#{@order.id}"}
            title={@order.id}
            class={[@link_class, "inline-flex items-center gap-1"]}
          >
            <span class="font-mono text-xs">{String.slice(@order.id, 0, 8)}</span>
            <.icon name="hero-arrow-right-mini" class="size-4" />
          </.link>
        </.field>
        <.field name={gettext("Bought")}>
          {time_to_string(@order.inserted_at, format: :short)}
        </.field>
        <.field name={gettext("Buyer")}>
          <div>{@order.user.full_name}</div>
          <a href={"mailto:#{@order.user.email}"} class={[@link_class, "text-muted-foreground"]}>
            {@order.user.email}
          </a>
        </.field>
        <.field name={gettext("Price")}>{"#{@order.price} SEK"}</.field>
        <.field :if={length(@order.tickets) > 1} name={gettext("Tickets")}>
          <div class="flex flex-wrap gap-1">
            <.link
              :for={tt <- @order.tickets}
              patch={~p"/admin/events/#{@event.id}/attendees/#{tt.id}?#{@list_params}"}
            >
              <.badge
                variant={if tt.id == @ticket.id, do: "default", else: "outline"}
                class="hover:bg-accent"
              >
                {Localizer.localize(tt.ticket_type).name}
              </.badge>
            </.link>
          </div>
        </.field>
        <.payment_details order={@order} payment_method={@payment_method} />
      </.section>

      <.dialog id="change-ticket-type-dialog">
        <.dialog_header>
          <.dialog_title>{gettext("Change Ticket Type")}</.dialog_title>
          <.dialog_description>
            {gettext("Select a new ticket type for this ticket.")}
          </.dialog_description>
        </.dialog_header>

        <.form
          for={%{}}
          phx-submit="change_ticket_type"
          phx-target={@myself}
          id="change-ticket-type-form"
        >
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

  attr :title, :string, required: true
  slot :inner_block, required: true
  slot :action

  defp section(assigns) do
    ~H"""
    <section>
      <div class="flex items-center justify-between border-b border-border pb-2">
        <h3 class="text-sm font-semibold text-foreground">{@title}</h3>
        {render_slot(@action)}
      </div>
      <dl class="divide-y divide-border">{render_slot(@inner_block)}</dl>
    </section>
    """
  end

  attr :name, :string, required: true
  slot :inner_block, required: true

  defp field(assigns) do
    ~H"""
    <div class="grid grid-cols-3 gap-4 py-3.5 text-sm">
      <dt class="text-muted-foreground">{@name}</dt>
      <dd class="col-span-2 min-w-0 wrap-break-word text-foreground">{render_slot(@inner_block)}</dd>
    </div>
    """
  end

  defp payment_details(%{order: %{stripe_checkout: %{} = checkout}} = assigns) do
    assigns = assign(assigns, checkout: checkout)

    ~H"""
    <.field name={gettext("Payment")}>
      <div>Stripe</div>
      <div class="font-mono text-xs text-muted-foreground">{@checkout.payment_intent_id}</div>
    </.field>
    <.field name={gettext("Card")}>
      <.async_result :let={payment_method} assign={@payment_method}>
        <:loading><span class="text-muted-foreground">{gettext("Loading...")}</span></:loading>
        <:failed :let={_failure}>
          <span class="text-muted-foreground">
            {gettext("There was an error loading the payment method")}
          </span>
        </:failed>
        <div class="flex items-center gap-x-2">
          <.payment_method_logo name={"paymentlogo-#{payment_method.card.brand}"} class="h-5" />
          <span class="sr-only">{payment_method.card.brand}</span>
          <span><span aria-hidden="true">••••</span> {payment_method.card.last4}</span>
        </div>
      </.async_result>
    </.field>
    """
  end

  defp payment_details(%{order: %{swish_checkout: %{} = checkout}} = assigns) do
    assigns = assign(assigns, checkout: checkout)

    ~H"""
    <.field name={gettext("Payment")}>
      <div>Swish</div>
      <div class="font-mono text-xs text-muted-foreground">{@checkout.swish_id}</div>
    </.field>
    <.field name={gettext("Swish number")}>
      <.async_result :let={payment_method} assign={@payment_method}>
        <:loading><span class="text-muted-foreground">{gettext("Loading...")}</span></:loading>
        <:failed :let={_failure}>
          <span class="text-muted-foreground">
            {gettext("There was an error loading the payment method")}
          </span>
        </:failed>
        <div class="flex items-center gap-x-2">
          <.payment_method_logo name="paymentlogo-swish" class="h-5" />
          <span>+{payment_method["payerAlias"]}</span>
        </div>
      </.async_result>
    </.field>
    """
  end

  defp payment_details(%{order: %{price: 0}} = assigns) do
    ~H"""
    <.field name={gettext("Payment")}>{gettext("Free")}</.field>
    """
  end

  defp payment_details(assigns), do: ~H""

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
