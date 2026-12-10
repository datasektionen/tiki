defmodule TikiWeb.OrderLive.Ticket do
  use TikiWeb, :live_view

  alias Tiki.Orders
  alias Tiki.Localizer

  @impl Phoenix.LiveView
  def render(assigns) do
    ~H"""
    <div class="space-y-8">
      <.back navigate={@return_to}>
        {gettext("Back to order")}
      </.back>

      <div class="">
        <div class="flex flex-col gap-4 sm:flex-row sm:gap-8">
          <div class="size-48">
            <.svg_qr data={@ticket.id} />
          </div>

          <div class="flex flex-col gap-4 sm:flex-row sm:gap-8">
            <div class="flex flex-col gap-2">
              <h2 class="text-foreground text-xl font-semibold tracking-tight">
                {gettext("Your ticket to %{event}",
                  event: Localizer.localize(@ticket.ticket_type.ticket_batch.event).name
                )}
              </h2>
              <h3 class="text-foreground mb-1">
                {Localizer.localize(@ticket.ticket_type).name}
              </h3>
              <p class="text-muted-foreground flex flex-row items-center gap-1 text-sm">
                <.icon name="hero-map-pin" class="text-muted-foreground size-4" />

                {@ticket.ticket_type.ticket_batch.event.location}
              </p>
              <p
                :if={@ticket.ticket_type.start_time}
                class="text-muted-foreground flex flex-row items-center gap-1 text-sm"
              >
                <.icon name="hero-calendar" class="text-muted-foreground size-4" />
                <time datetime={@ticket.ticket_type.start_time}>
                  {time_to_string(@ticket.ticket_type.start_time, format: :short)}
                </time>
              </p>
              <p class="text-muted-foreground text-sm">
                {Localizer.localize(@ticket.ticket_type).description}
              </p>
            </div>
          </div>
        </div>

        <h2 class="text-foreground text-base/7 mt-8 font-semibold">
          {gettext("Ticket information")}
        </h2>
        <hr role="presentation" class="border-border mt-4 w-full border-t" />
        <%= if @ticket.form_response do %>
          <dl
            id="ticket-information"
            class="text-sm/6 grid grid-cols-1 sm:grid-cols-[min(50%,theme(spacing.80))_auto] sm:text-sm/6"
          >
            <%= for {label, value} <- information_rows(@ticket.form_response) do %>
              <dt class="border-border text-muted-foreground col-start-1 border-t pt-3 first:border-none sm:py-3">
                {label}
              </dt>
              <dd class="text-foreground pt-1 pb-3 sm:border-border sm:[&amp;:nth-child(2)]:border-none sm:border-t sm:py-3">
                {value}
              </dd>
            <% end %>
          </dl>
        <% else %>
          <div
            id="ticket-information-missing"
            class="flex flex-col gap-3 py-4 sm:flex-row sm:items-center sm:justify-between"
          >
            <p class="text-error flex items-center gap-2 text-sm font-medium">
              <.icon name="hero-exclamation-triangle" />
              {(@details_required &&
                  gettext("You need to fill in attendance information for this ticket")) ||
                gettext("Confirm attendee details")}
            </p>
          </div>
        <% end %>
      </div>

      <.link {@form_link}>
        <.button id="ticket-edit-details" variant="secondary">
          {if @ticket.form_response, do: gettext("Edit details"), else: gettext("Fill in details")}
        </.button>
      </.link>
    </div>
    """
  end

  @impl Phoenix.LiveView
  def mount(%{"id" => ticket_id} = _params, _session, socket) do
    # TODO: fix this preloading nonsense
    ticket =
      Orders.get_ticket!(ticket_id)
      |> Tiki.Repo.preload(ticket_type: [ticket_batch: :event])

    embedded? = socket.assigns.live_action == :embedded_show

    order_url =
      if embedded?,
        do: ~p"/embed/orders/#{ticket.order_id}",
        else: ~p"/orders/#{ticket.order_id}"

    details_required =
      is_nil(ticket.form_response) and
        MapSet.member?(
          Tiki.Forms.forms_with_required_questions([ticket.ticket_type.form_id]),
          ticket.ticket_type.form_id
        )

    {:ok,
     assign(socket, ticket: ticket, details_required: details_required)
     |> assign(form_link: form_link(ticket, embedded?))
     |> assign(return_to: order_url)}
  end

  defp information_rows(response) do
    [{gettext("Name"), response.attendee_name}, {gettext("Email"), response.attendee_email}] ++
      for row <- Tiki.Forms.answer_rows(response),
          do: {row.question.name, Enum.join(row.values, ", ")}
  end

  # The attendees page isn't embeddable, so the embedded shop opens it in a new tab.
  defp form_link(ticket, embedded?) do
    query = %{ticket: ticket.id, return_to: ~p"/tickets/#{ticket}"}
    path = ~p"/orders/#{ticket.order_id}/attendees?#{query}"

    if embedded?, do: %{href: path, target: "_blank"}, else: %{navigate: path}
  end
end
