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
              <h2 class="text-xl font-semibold tracking-tight text-foreground">
                {gettext("Your ticket to %{event}",
                  event: Localizer.localize(@ticket.ticket_type.ticket_batch.event).name
                )}
              </h2>
              <h3 class="mb-1 text-foreground">
                {Localizer.localize(@ticket.ticket_type).name}
              </h3>
              <p class="flex flex-row items-center gap-1 text-sm text-muted-foreground">
                <.icon name="hero-map-pin" class="size-4 text-muted-foreground" />

                {@ticket.ticket_type.ticket_batch.event.location}
              </p>
              <p
                :if={@ticket.ticket_type.start_time}
                class="flex flex-row items-center gap-1 text-sm text-muted-foreground"
              >
                <.icon name="hero-calendar" class="size-4 text-muted-foreground" />
                <time datetime={@ticket.ticket_type.start_time}>
                  {time_to_string(@ticket.ticket_type.start_time, format: :short)}
                </time>
              </p>
              <p class="text-sm text-muted-foreground">
                {Localizer.localize(@ticket.ticket_type).description}
              </p>
            </div>
          </div>
        </div>

        <h2 class="mt-8 text-base/7 font-semibold text-foreground">
          {gettext("Ticket information")}
        </h2>
        <hr role="presentation" class="mt-4 w-full border-t border-border" />
        <%= if @ticket.form_response do %>
          <dl
            id="ticket-information"
            class="grid grid-cols-1 text-sm/6 sm:grid-cols-[min(50%,--spacing(80))_auto] sm:text-sm/6"
          >
            <%= for {label, value} <- information_rows(@ticket.form_response) do %>
              <dt class="col-start-1 border-t border-border pt-3 text-muted-foreground first:border-none sm:py-3">
                {label}
              </dt>
              <dd class="sm:[&amp;:nth-child(2)]:border-none pt-1 pb-3 text-foreground sm:border-t sm:border-border sm:py-3">
                {value}
              </dd>
            <% end %>
          </dl>
        <% else %>
          <div
            :if={!@anonymized}
            id="ticket-information-missing"
            class="flex flex-col gap-3 py-4 sm:flex-row sm:items-center sm:justify-between"
          >
            <p class="flex items-center gap-2 text-sm font-medium text-error">
              <.icon name="hero-exclamation-triangle" />
              {(@details_required &&
                  gettext("You need to fill in attendance information for this ticket")) ||
                gettext("Confirm attendee details")}
            </p>
          </div>
          <p
            :if={@anonymized}
            id="ticket-answers-anonymized"
            class="flex items-center gap-2 py-4 text-sm text-muted-foreground"
          >
            <.icon name="hero-shield-check" class="size-4 shrink-0" />
            {gettext("Answers anonymised on %{date}.",
              date: date_to_string(@ticket.order.event.form_answers_anonymized_at)
            )}
          </p>
        <% end %>
      </div>

      <.link :if={!@anonymized} navigate={form_path(@ticket)}>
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
      |> Tiki.Repo.preload(ticket_type: [ticket_batch: :event], order: :event)

    details_required =
      is_nil(ticket.form_response) and
        MapSet.member?(
          Tiki.Forms.forms_with_required_questions([ticket.ticket_type.form_id]),
          ticket.ticket_type.form_id
        )

    {:ok,
     assign(socket, ticket: ticket, details_required: details_required)
     |> assign(anonymized: Tiki.Forms.anonymized?(ticket.order.event))
     |> assign(return_to: ~p"/orders/#{ticket.order_id}")}
  end

  defp information_rows(response) do
    [{gettext("Name"), response.attendee_name}, {gettext("Email"), response.attendee_email}] ++
      for row <- Tiki.Forms.answer_rows(response),
          do: {row.question.name, Enum.join(row.values, ", ")}
  end

  defp form_path(ticket) do
    query = %{ticket: ticket.id, return_to: ~p"/tickets/#{ticket}"}
    ~p"/orders/#{ticket.order_id}/attendees?#{query}"
  end
end
