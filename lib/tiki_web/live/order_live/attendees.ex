defmodule TikiWeb.OrderLive.Attendees do
  @moduledoc """
  The one place where buyers fill in and edit the attendee details of the
  tickets in an order.

  Right after checkout (`?from=checkout`) it is a step of the purchase, with a
  "Skip for now" link. Opened later, it is a plain page with a back link
  (`?return_to=`). `?ticket=<id>` opens that ticket; otherwise the first ticket
  without details is open. One ticket is open at a time, and saving it opens
  the next ticket that still needs details.
  """
  use TikiWeb, :live_view

  alias Tiki.Forms
  alias Tiki.Localizer
  alias Tiki.Orders

  import TikiWeb.Component.Card
  import TikiWeb.Component.Badge

  @impl Phoenix.LiveView
  def render(assigns) do
    ~H"""
    <div class="space-y-6">
      <.back :if={!@from_checkout} navigate={@return_to}>
        {gettext("Back")}
      </.back>

      <div class="space-y-2">
        <p
          :if={@from_checkout}
          id="attendees-paid"
          class="flex items-center gap-2 text-sm font-medium text-success"
        >
          <.icon name="hero-check-circle" class="size-5" />
          {gettext("Payment complete")}
        </p>
        <h1 class="text-xl font-bold tracking-tight text-foreground sm:text-2xl">
          {if @from_checkout,
            do: gettext("Fill in attendee details"),
            else: gettext("Attendee details")}
        </h1>
        <p class="max-w-2xl text-sm text-muted-foreground">
          {ngettext(
            "The organizer needs some details for your ticket. You can change them later.",
            "The organizer needs some details for each of your tickets. You can change them later.",
            length(@tickets)
          )}
        </p>
      </div>

      <div class="grid grid-cols-1 gap-6 lg:grid-cols-3 lg:grid-rows-[auto_1fr] lg:gap-8">
        <%!-- Event and progress: first on mobile, top of the sidebar on desktop --%>
        <.card id="attendees-summary" class="lg:col-start-3 lg:row-start-1">
          <div class="space-y-4 p-4 sm:p-6">
            <div class="space-y-2">
              <h2 class="font-semibold text-foreground">{@event.name}</h2>
              <div class="flex flex-col gap-1 text-sm text-muted-foreground">
                <span :if={@event.start_time} class="inline-flex items-center gap-2">
                  <.icon name="hero-calendar" class="size-4 shrink-0" />
                  <time datetime={@event.start_time}>
                    {time_to_string(@event.start_time, format: :short)}
                  </time>
                </span>
                <span :if={@event.location} class="inline-flex items-center gap-2">
                  <.icon name="hero-map-pin" class="size-4 shrink-0" />
                  {@event.location}
                </span>
              </div>
            </div>

            <div :if={length(@tickets) > 1} id="attendees-progress" class="space-y-2">
              <div class="flex items-baseline justify-between text-sm">
                <span class="font-medium text-foreground">{gettext("Progress")}</span>
                <span class="text-muted-foreground">
                  {gettext("%{done} of %{total} tickets done",
                    done: map_size(@responses),
                    total: length(@tickets)
                  )}
                </span>
              </div>
              <div class="h-1.5 w-full overflow-hidden rounded-full bg-muted">
                <div
                  class="h-full rounded-full bg-primary transition-all"
                  style={"width: #{div(map_size(@responses) * 100, length(@tickets))}%"}
                />
              </div>
            </div>
          </div>
        </.card>

        <div class="space-y-4 lg:col-span-2 lg:col-start-1 lg:row-span-2 lg:row-start-1">
          <.card
            :for={{ticket, index} <- Enum.with_index(@tickets, 1)}
            id={"attendee-#{ticket.id}"}
            class="overflow-hidden"
          >
            <div class="flex items-center gap-4 p-4 sm:px-6">
              <.step_marker
                number={index}
                state={
                  cond do
                    @active_id == ticket.id -> :active
                    @responses[ticket.id] -> :done
                    true -> :todo
                  end
                }
              />
              <div class="min-w-0 flex-1">
                <h3 class="truncate font-semibold text-foreground">
                  {ticket.ticket_type.name}
                </h3>
                <p
                  :if={@responses[ticket.id]}
                  class="truncate text-sm text-muted-foreground"
                >
                  {@responses[ticket.id].attendee_name}
                </p>
              </div>
              <.status_badge
                ticket={ticket}
                response={@responses[ticket.id]}
                required_form_ids={@required_form_ids}
              />
            </div>

            <%= cond do %>
              <% @active_id == ticket.id -> %>
                <.form
                  for={@response_form}
                  id="attendee-form"
                  phx-change="validate"
                  phx-submit="save"
                  class="border-t border-border"
                >
                  <div class="space-y-6 p-4 sm:p-6">
                    <p
                      :if={@form.description not in [nil, ""]}
                      id="attendee-form-description"
                      class="text-sm whitespace-pre-line text-muted-foreground"
                      phx-no-format
                    >{@form.description}</p>
                    <.attendee_fields
                      form={@response_form}
                      questions={@questions}
                      stored_until={@stored_until}
                      contact_email={@contact_email}
                    />
                  </div>
                  <div class="flex justify-end border-t border-border bg-muted/40 px-4 py-3 sm:px-6">
                    <.button id="attendee-save" phx-disable-with={gettext("Saving...")}>
                      {if next_ticket_id(@tickets, @responses, ticket.id),
                        do: gettext("Save and continue"),
                        else: gettext("Save")}
                    </.button>
                  </div>
                </.form>
              <% @responses[ticket.id] -> %>
                <div class="flex items-start gap-4 border-t border-border p-4 sm:px-6">
                  <.response_summary response={@responses[ticket.id]} />
                  <.button
                    id={"attendee-edit-#{ticket.id}"}
                    variant="outline"
                    size="sm"
                    phx-click="open"
                    phx-value-id={ticket.id}
                  >
                    {gettext("Edit")}
                  </.button>
                </div>
              <% true -> %>
                <div class="flex items-center justify-between gap-4 border-t border-border p-4 sm:px-6">
                  <p class="text-sm text-muted-foreground">
                    {gettext("Who is this ticket for?")}
                  </p>
                  <.button
                    id={"attendee-open-#{ticket.id}"}
                    variant="secondary"
                    size="sm"
                    phx-click="open"
                    phx-value-id={ticket.id}
                  >
                    {gettext("Fill in")}
                  </.button>
                </div>
            <% end %>
          </.card>
        </div>

        <%!-- Ways out: below the tickets on mobile, under the summary on desktop --%>
        <div class="lg:col-start-3 lg:row-start-2 lg:self-start">
          <%= cond do %>
            <% map_size(@responses) == length(@tickets) and @from_checkout -> %>
              <div id="attendees-done" class="flex flex-col items-center gap-3 text-center">
                <p class="flex items-center gap-2 text-sm font-medium text-foreground">
                  <.icon name="hero-check-circle" class="size-5 text-success" />
                  {gettext("All done! Your tickets are ready.")}
                </p>
                <.button id="attendees-view-order" class="w-full" navigate={@order_path}>
                  {gettext("View your tickets")}
                </.button>
              </div>
            <% @from_checkout -> %>
              <div class="flex flex-col items-center gap-1 text-center">
                <.button id="attendees-skip" variant="ghost" class="w-full" navigate={@order_path}>
                  {gettext("Skip for now")}
                </.button>
                <p class="text-xs text-muted-foreground">
                  {gettext("You can fill in the details later from your order.")}
                </p>
              </div>
            <% is_nil(@active_id) -> %>
              <%!-- Hidden while a form is open, so it isn't mistaken for saving it --%>
              <.button id="attendees-back" variant="secondary" class="w-full" navigate={@return_to}>
                {gettext("Done")}
              </.button>
            <% true -> %>
          <% end %>
        </div>
      </div>
    </div>
    """
  end

  attr :ticket, :any, required: true
  attr :response, :any, required: true
  attr :required_form_ids, :any, required: true

  defp status_badge(assigns) do
    ~H"""
    <%= cond do %>
      <% @response -> %>
        <.badge variant="success" class="shrink-0">
          <.icon name="hero-check-mini" class="mr-1 size-3.5" />{gettext("Done")}
        </.badge>
      <% MapSet.member?(@required_form_ids, @ticket.ticket_type.form_id) -> %>
        <.badge variant="outline" class="shrink-0 text-error">{gettext("Required")}</.badge>
      <% true -> %>
        <.badge variant="outline" class="shrink-0 text-muted-foreground">
          {gettext("Not filled in")}
        </.badge>
    <% end %>
    """
  end

  attr :number, :integer, required: true
  attr :state, :atom, values: [:active, :done, :todo], required: true

  defp step_marker(assigns) do
    ~H"""
    <div class={[
      "flex size-8 shrink-0 items-center justify-center rounded-full text-sm font-semibold",
      @state == :active && "bg-primary text-primary-foreground",
      @state == :done && "bg-success-background text-success",
      @state == :todo && "border border-border text-muted-foreground"
    ]}>
      <%= if @state == :done do %>
        <.icon name="hero-check-mini" class="size-5" />
      <% else %>
        {@number}
      <% end %>
    </div>
    """
  end

  attr :response, Forms.Response, required: true

  defp response_summary(assigns) do
    ~H"""
    <dl class="grid min-w-0 flex-1 grid-cols-1 gap-x-6 gap-y-3 text-sm sm:grid-cols-2">
      <div class="min-w-0">
        <dt class="text-muted-foreground">{gettext("Name")}</dt>
        <dd class="mt-0.5 truncate font-medium text-foreground">{@response.attendee_name}</dd>
      </div>
      <div class="min-w-0">
        <dt class="text-muted-foreground">{gettext("Email")}</dt>
        <dd class="mt-0.5 truncate font-medium text-foreground">{@response.attendee_email}</dd>
      </div>
      <div :for={row <- Forms.answer_rows(@response)} class="min-w-0">
        <dt class="text-muted-foreground">{row.question.name}</dt>
        <dd class="mt-0.5 font-medium wrap-break-word text-foreground">
          {Enum.join(row.values, ", ")}
        </dd>
      </div>
    </dl>
    """
  end

  @impl Phoenix.LiveView
  def mount(%{"id" => id} = params, _session, socket) do
    order =
      Orders.get_order!(id)
      |> Tiki.Repo.preload(tickets: [form_response: [form: :questions]], event: :team)

    if Forms.anonymized?(order.event),
      do: {:ok, push_navigate(socket, to: order_path(order))},
      else: mount_order(order, params, socket)
  end

  defp mount_order(order, params, socket) do
    tickets =
      order.tickets
      |> Enum.sort_by(& &1.id)
      |> Enum.map(fn ticket -> Map.update!(ticket, :ticket_type, &Localizer.localize/1) end)

    responses =
      for %{form_response: %Forms.Response{} = response} = ticket <- tickets,
          into: %{},
          do: {ticket.id, response}

    required_form_ids =
      tickets |> Enum.map(& &1.ticket_type.form_id) |> Forms.forms_with_required_questions()

    order_path = order_path(order)

    socket =
      socket
      |> assign(order: order, tickets: tickets, responses: responses)
      |> assign(event: Localizer.localize(order.event))
      |> assign(stored_until: Forms.anonymization_date(order.event))
      |> assign(contact_email: order.event.team.contact_email)
      |> assign(required_form_ids: required_form_ids)
      |> assign(from_checkout: params["from"] == "checkout")
      |> assign(order_path: order_path)
      |> assign(return_to: local_path(params["return_to"]) || order_path)
      |> assign(page_title: gettext("Attendee details"))

    first =
      if Enum.any?(tickets, &(&1.id == params["ticket"])),
        do: params["ticket"],
        else: next_ticket_id(tickets, responses, nil)

    {:ok, open_ticket(socket, first)}
  end

  @impl Phoenix.LiveView
  def handle_event("open", %{"id" => ticket_id}, socket) do
    if Enum.any?(socket.assigns.tickets, &(&1.id == ticket_id)) do
      {:noreply, open_ticket(socket, ticket_id)}
    else
      {:noreply, socket}
    end
  end

  def handle_event("validate", %{"form_response" => params}, socket) do
    changeset =
      socket.assigns.form
      |> Forms.change_response(socket.assigns.response, params)
      |> Map.put(:action, :validate)

    {:noreply, assign_response_form(socket, changeset)}
  end

  def handle_event("save", %{"form_response" => params}, socket) do
    ticket = active_ticket(socket)

    case Forms.save_response(ticket, params) do
      {:ok, response} ->
        response = Tiki.Repo.preload(response, form: :questions)
        responses = Map.put(socket.assigns.responses, ticket.id, response)

        socket =
          case next_ticket_id(socket.assigns.tickets, responses, ticket.id) do
            nil -> put_flash(socket, :info, gettext("Saved"))
            _next -> socket
          end

        {:noreply,
         socket
         |> assign(responses: responses)
         |> open_ticket(next_ticket_id(socket.assigns.tickets, responses, ticket.id))}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign_response_form(socket, changeset)}

      {:error, :anonymized} ->
        {:noreply, push_navigate(socket, to: socket.assigns.order_path)}
    end
  end

  # The first other ticket without details after `after_id`, wrapping around.
  defp next_ticket_id(tickets, responses, after_id) do
    {before, rest} =
      case Enum.find_index(tickets, &(&1.id == after_id)) do
        nil -> {[], tickets}
        index -> Enum.split(tickets, index + 1)
      end

    Enum.find_value(rest ++ before, fn ticket ->
      if ticket.id != after_id and !Map.has_key?(responses, ticket.id), do: ticket.id
    end)
  end

  defp open_ticket(socket, nil), do: assign(socket, active_id: nil)

  defp open_ticket(socket, ticket_id) do
    socket = assign(socket, active_id: ticket_id)
    ticket = active_ticket(socket)
    {form, response} = Forms.form_and_response(ticket)

    questions = form.questions |> Localizer.localize() |> Map.new(&{&1.id, &1})

    socket
    |> assign(form: Localizer.localize(form), questions: questions)
    |> assign(response: prefill(socket, ticket, response))
    |> then(&assign_response_form(&1, Forms.change_response(form, &1.assigns.response)))
  end

  # The first ticket of the order is usually the buyer's own.
  defp prefill(socket, ticket, %Forms.Response{id: nil} = response) do
    %{order: order, tickets: [first | _]} = socket.assigns

    if ticket.id == first.id and order.user do
      %{response | attendee_name: order.user.full_name, attendee_email: order.user.email}
    else
      response
    end
  end

  defp prefill(_socket, _ticket, response), do: response

  defp active_ticket(socket),
    do: Enum.find(socket.assigns.tickets, &(&1.id == socket.assigns.active_id))

  # Input ids are unique per ticket, so LiveView builds fresh inputs when another
  # ticket opens instead of reusing (and keeping the value of) the focused one.
  defp assign_response_form(socket, changeset) do
    id = "ticket-#{socket.assigns.active_id}"
    assign(socket, response_form: to_form(changeset, as: :form_response, id: id))
  end

  # Only follow `return_to` within this site.
  defp local_path("/" <> rest = path) do
    if String.starts_with?(rest, ["/", "\\"]), do: nil, else: path
  end

  defp local_path(_), do: nil

  defp order_path(order), do: ~p"/orders/#{order.id}"
end
