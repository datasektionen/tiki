defmodule TikiWeb.OrderLive.Show do
  use TikiWeb, :live_view

  alias Tiki.Orders
  alias Tiki.Localizer
  alias Tiki.Stripe

  import TikiWeb.Component.Card
  import TikiWeb.Component.Skeleton

  @impl Phoenix.LiveView
  def render(assigns) do
    ~H"""
    <div
      class="space-y-2 sm:flex sm:items-baseline sm:justify-between sm:space-y-0 sm:px-0"
      phx-mounted={JS.dispatch("embedded:order", detail: %{order: @order.id})}
    >
      <div class="flex sm:items-baseline sm:space-x-4">
        <h1 class="text-foreground text-xl font-bold tracking-tight sm:text-2xl">
          {gettext("Thank you for your order!")}
        </h1>
        <.link
          :if={@live_action in [:show, :receipt]}
          navigate={~p"/orders/#{@order.id}/receipt"}
          class="text-secondary-foreground hidden text-sm font-medium hover:text-secondary-foreground/80 sm:block"
        >
          {gettext("View receipt")} <span aria-hidden="true"> &rarr;</span>
        </.link>
      </div>
      <p class="text-muted-foreground text-sm">
        <!-- TODO: Proper time  -->
        {gettext("Order placed")}

        <time datetime={@order.updated_at}>
          {Tiki.Cldr.DateTime.to_string!(@order.updated_at, format: :short)}
        </time>
      </p>
      <.link
        :if={@live_action in [:show, :receipt]}
        navigate={~p"/orders/#{@order.id}/receipt"}
        class="text-sm font-medium sm:hidden"
      >
        {gettext("View receipt")} <span aria-hidden="true"> &rarr;</span>
      </.link>
    </div>

    <div
      :if={@missing_details > 0}
      id="missing-details-banner"
      class="border-border mt-6 flex flex-col gap-3 rounded-xl border px-4 py-4 sm:flex-row sm:items-center sm:justify-between sm:px-6"
    >
      <p class="text-foreground flex items-center gap-2 text-sm font-medium">
        <.icon name="hero-user-group" class="text-muted-foreground size-5 shrink-0" />
        {ngettext(
          "1 ticket still needs attendee details",
          "%{count} tickets still need attendee details",
          @missing_details
        )}
      </p>
      <.link {attendees_link(@order, @live_action)}>
        <.button id="missing-details-fill-in" size="sm">
          {gettext("Fill in details")}
        </.button>
      </.link>
    </div>

    <div class="mt-6">
      <h2 class="sr-only">{gettext("Tickets")}</h2>

      <div class="space-y-4 md:space-y-8">
        <.card :for={ticket <- @order.tickets}>
          <div class="px-4 py-6 sm:px-6 lg:grid lg:grid-cols-12 lg:gap-x-8 lg:p-8">
            <div class="flex lg:col-span-7">
              <.link class="size-24" navigate={ticket_path(ticket, @live_action)}>
                <.svg_qr data={ticket.id} />
              </.link>
              <div class="ml-6">
                <.link navigate={ticket_path(ticket, @live_action)}>
                  <h3 class="text-foreground text-base font-medium">
                    {Localizer.localize(ticket.ticket_type).name}
                    <span aria-hidden="true"> &rarr;</span>
                  </h3>
                </.link>
                <p class="text-foreground mt-2 text-sm font-medium">
                  {ticket.ticket_type.price} SEK
                </p>
                <p class="text-muted-foreground mt-3 text-sm">
                  {Localizer.localize(ticket.ticket_type).description}
                </p>
              </div>
            </div>
            <div :if={ticket.form_response} class="mt-6 lg:col-span-5 lg:mt-0">
              <dl class="grid gap-x-6 gap-y-4 text-sm sm:grid-cols-2">
                <div>
                  <dt class="text-foreground font-medium">
                    {gettext("Name")}
                  </dt>
                  <dd class="text-muted-foreground mt-3">
                    <span class="block">
                      {ticket.form_response.attendee_name}
                    </span>
                  </dd>
                </div>
                <div>
                  <dt class="text-foreground font-medium">
                    {gettext("Contact information")}
                  </dt>
                  <dd class="text-muted-foreground mt-3 space-y-3">
                    <p>
                      {ticket.form_response.attendee_email}
                    </p>
                  </dd>
                </div>
              </dl>
            </div>
          </div>

          <div
            :if={!ticket.form_response}
            id={"ticket-details-prompt-#{ticket.id}"}
            class="border-border flex flex-row items-center justify-between border-t px-4 py-6 sm:px-6 lg:gap-x-8 lg:p-8"
          >
            <p
              id={"ticket-details-required-#{ticket.id}"}
              class="text-error flex items-center gap-2 text-sm font-medium"
            >
              <.icon name="hero-exclamation-triangle" />
              {(MapSet.member?(@required_form_ids, ticket.ticket_type.form_id) &&
                  gettext("You need to fill in attendance information for this ticket")) ||
                gettext("Confirm attendee details")}
            </p>

            <.link {attendees_link(@order, @live_action, ticket)}>
              <.button id={"ticket-details-fill-in-#{ticket.id}"} variant="secondary">
                {gettext("Fill in")}
              </.button>
            </.link>
          </div>
        </.card>

        <.card>
          <h2 class="sr-only">
            {gettext("Billing summary")}
          </h2>

          <div class="px-4 py-6 sm:rounded-lg sm:px-6 lg:grid lg:grid-cols-12 lg:gap-x-8 lg:px-8 lg:py-8">
            <dl class="grid grid-cols-1 gap-6 text-sm sm:grid-cols-2 md:grid-cols-2 md:gap-x-8 lg:col-span-7">
              <div>
                <dt class="text-foreground font-medium">
                  {gettext("Order information")}
                </dt>
                <dd class="text-muted-foreground mt-3">
                  <span class="block">
                    {@order.user.full_name}
                  </span>
                  <span class="block">
                    {@order.user.email}
                  </span>
                </dd>
              </div>
              <div>
                <dt class="text-foreground font-medium">
                  {gettext("Payment information")}
                </dt>

                <div class="mt-4">
                  <.async_result :let={payment_method} assign={@payment_method}>
                    <:loading>
                      <.skeleton class="h-10 w-full" />
                    </:loading>
                    <:failed :let={_failure}>
                      {gettext("There was an error loading the payment method")}
                    </:failed>
                    <.payment_method payment_method={payment_method} />
                  </.async_result>
                </div>
              </div>
            </dl>

            <dl class="divide-border mt-8 divide-y text-sm lg:col-span-5 lg:mt-0">
              <div class="flex items-center justify-between pb-4">
                <dt class="text-muted-foreground">
                  {gettext("Subtotal")}
                </dt>
                <dd class="text-foreground font-medium">
                  {@order.price} SEK
                </dd>
              </div>
              <div class="flex items-center justify-between py-4">
                <dt class="text-muted-foreground">
                  {gettext("VAT")}
                </dt>
                <dd class="text-foreground font-medium">
                  0 SEK
                </dd>
              </div>
              <div class="flex items-center justify-between pt-4">
                <dt class="text-foreground font-medium">{gettext("Order total")}</dt>
                <dd class="text-accent-foreground font-medium">
                  {@order.price} SEK
                </dd>
              </div>
            </dl>
          </div>
        </.card>
      </div>

      <.dialog
        :if={@live_action == :receipt}
        id="receipt-dialog"
        show
        on_cancel={JS.navigate(~p"/orders/#{@order.id}")}
      >
        <.header class="border-none">
          {gettext("Receipt")}
        </.header>

        <div>
          <p class="text-sm font-semibold">{gettext("Event")}</p>
          <p class="text-muted-foreground text-sm">{@order.event.name}</p>
        </div>

        <div>
          <p class="text-sm font-semibold">{gettext("Order reference")}</p>
          <p class="text-muted-foreground text-sm">{@order.id}</p>
        </div>

        <div>
          <p class="text-sm font-semibold">{gettext("Buyer")}</p>
          <p class="text-muted-foreground text-sm">{@order.user.full_name}</p>
          <p class="text-muted-foreground text-sm">{@order.user.email}</p>
        </div>
        <div>
          <p class="text-sm font-semibold">{gettext("Seller")}</p>
          <div class="text-muted-foreground whitespace-pre text-sm" phx-no-format>{gettext("Konglig Datasektionen (Org id. 802412-7709)
    Fack vid THS
    100 44 Stockholm")}
          </div>
        </div>
        <div>
          <p class="text-sm font-semibold">{gettext("Purchase date")}</p>
          <time datetime={@order.updated_at} class="text-muted-foreground text-sm">
            {time_to_string(@order.updated_at, format: :short)}
          </time>
        </div>

        <table class="w-full border-collapse border-spacing-0">
          <tbody class="text-sm">
            <tr :for={%{ticket_type: tt, count: count} <- @order_summary} class="border-t">
              <th class="py-1 pr-2 text-left">{tt.name}</th>
              <td class="whitespace-nowrap py-1 pr-2 text-right">
                {"#{count} x #{tt.price} kr"}
              </td>
              <td class="whitespace-nowrap py-1 text-right">
                {tt.price * count} kr
              </td>
            </tr>
          </tbody>
          <tr class="border-border border-t-2 text-sm font-semibold">
            <th></th>
            <td class="whitespace-nowrap py-1 pr-2 text-right uppercase">
              {gettext("Total")}
            </td>
            <td class="whitespace-nowrap py-1 text-right">
              {@order.price} kr
            </td>
          </tr>

          <tr class="text-sm">
            <th></th>
            <td class="whitespace-nowrap py-1 pr-2 text-right uppercase">
              {gettext("Incl. VAT")}
            </td>
            <td class="whitespace-nowrap py-1 text-right">
              {@order.price} kr
            </td>
          </tr>
        </table>
      </.dialog>
    </div>
    """
  end

  @impl Phoenix.LiveView
  def mount(%{"id" => id}, _session, socket) do
    # TODO: fix this preloading nonsense
    order =
      Orders.get_order!(id)
      |> Tiki.Repo.preload(tickets: :form_response)

    required_form_ids =
      order.tickets
      |> Enum.map(& &1.ticket_type.form_id)
      |> Tiki.Forms.forms_with_required_questions()

    missing_details = Enum.count(order.tickets, &is_nil(&1.form_response))

    {:ok,
     assign(socket, order: order, required_form_ids: required_form_ids)
     |> assign(missing_details: missing_details)
     |> assign_async(:payment_method, fn ->
       payment_method =
         cond do
           order.stripe_checkout ->
             Tiki.Checkouts.retrieve_stripe_payment_method(
               order.stripe_checkout.payment_method_id
             )

           order.swish_checkout ->
             Tiki.Checkouts.get_swish_payment_request(order.swish_checkout.swish_id)

           true ->
             {:ok, gettext("Free")}
         end

       case payment_method do
         {:ok, payment_method} -> {:ok, %{payment_method: payment_method}}
         {:error, error} -> {:error, error}
       end
     end)}
  end

  @impl Phoenix.LiveView
  def handle_params(_params, _uri, socket)
      when socket.assigns.live_action in [:receipt, :embedded_receipt] do
    order_summary =
      socket.assigns.order.tickets
      |> Enum.group_by(fn t -> t.ticket_type end)
      |> Enum.map(fn {tt, tickets} ->
        %{ticket_type: tt, count: Enum.count(tickets)}
      end)

    {:noreply, assign(socket, order_summary: order_summary)}
  end

  def handle_params(_, _, socket), do: {:noreply, socket}

  defp payment_method(
         %{payment_method: %Stripe.PaymentMethod{card: _card}} =
           assigns
       ) do
    ~H"""
    <dd class="mt-4 flex flex-wrap">
      <.payment_method_logo name={"paymentlogo-#{@payment_method.card.brand}"} class="h-5" />
      <p class="sr-only">
        {@payment_method.card.brand}
      </p>
      <div class="ml-4">
        <p class="text-foreground">
          <span aria-hidden="true">••••</span> <span>{@payment_method.card.last4}</span>
        </p>
        <p class="text-muted-foreground">
          {gettext("Expires")}
          <span>
            {@payment_method.card.exp_month}/{rem(@payment_method.card.exp_year, 100)}
          </span>
        </p>
      </div>
    </dd>
    """
  end

  defp payment_method(
         %{payment_method: %{"payerAlias" => _payer_alias}} =
           assigns
       ) do
    ~H"""
    <dd class="flex flex-wrap">
      <.payment_method_logo name="paymentlogo-swish" class="h-5" />
      <p class="sr-only">Swish</p>
      <div class="ml-4">
        <p class="text-foreground">
          <span>+{@payment_method["payerAlias"]}</span>
        </p>
      </div>
    </dd>
    """
  end

  defp payment_method(%{payment_method: method} = assigns) when is_binary(method) do
    ~H"""
    <dd class="flex flex-wrap">
      <div>
        <p class="text-foreground">
          <span>{@payment_method}</span>
        </p>
      </div>
    </dd>
    """
  end

  # The attendees page isn't embeddable, so the embedded shop opens it in a new tab.
  defp attendees_link(order, live_action, ticket \\ nil) do
    query = if ticket, do: %{ticket: ticket.id}, else: %{}
    path = ~p"/orders/#{order.id}/attendees?#{query}"

    if live_action == :embedded_show,
      do: %{href: path, target: "_blank"},
      else: %{navigate: path}
  end

  defp ticket_path(ticket, live_action) do
    case live_action do
      :embedded_show -> ~p"/embed/tickets/#{ticket}?return_to=/embed/orders/#{ticket.order_id}"
      :show -> ~p"/tickets/#{ticket}?return_to=/orders/#{ticket.order_id}"
      :receipt -> ~p"/tickets/#{ticket}?return_to=/orders/#{ticket.order_id}"
    end
  end
end
