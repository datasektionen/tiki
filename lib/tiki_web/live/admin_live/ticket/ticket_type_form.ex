defmodule TikiWeb.AdminLive.Ticket.TicketTypeFormComponent do
  use TikiWeb, :live_component

  alias Tiki.Tickets
  alias Tiki.Tickets.TicketType
  alias TikiWeb.FieldLabels
  alias TikiWeb.BilingualTranslation

  import TikiWeb.Component.Alert

  @impl true
  def render(assigns) do
    ~H"""
    <div>
      <.header>
        {title(@action)}
        <:subtitle>
          {gettext(
            "Manage ticket types for your event. Each ticket type needs to be assigned to a batch before they can be created."
          )}
        </:subtitle>
      </.header>

      <.simple_form
        for={@form}
        id="ticket_type-form"
        phx-change="validate"
        phx-submit="save"
        phx-target={@myself}
      >
        <.bilingual_input
          field_en={@form[:name]}
          field_sv={@form[:name_sv]}
          type="text"
          label={gettext("Name")}
          type_context="ticket name"
          target={@myself}
          translation={@translation}
        />

        <.bilingual_input
          field_en={@form[:description]}
          field_sv={@form[:description_sv]}
          type="textarea"
          label={gettext("Description")}
          type_context="ticket description"
          target={@myself}
          translation={@translation}
        />
        <.input
          field={@form[:start_time]}
          type="datetime-local"
          label={FieldLabels.label(TicketType, :start_time)}
          description={FieldLabels.description(TicketType, :start_time)}
        />
        <.input
          field={@form[:end_time]}
          type="datetime-local"
          label={FieldLabels.label(TicketType, :end_time)}
          description={FieldLabels.description(TicketType, :end_time)}
        />

        <.input
          :if={@forms != [] and @event.default_form_id != nil}
          field={@form[:form_id]}
          type="select"
          label={FieldLabels.label(TicketType, :form)}
          options={options_for_forms(@forms)}
          default={@event.default_form_id}
        />

        <.input
          :if={@forms != [] and @event.default_form_id == nil}
          field={@form[:form_id]}
          type="select"
          label={FieldLabels.label(TicketType, :form)}
          options={options_for_forms(@forms)}
          prompt={gettext("Select a form")}
        />

        <.alert :if={@forms == []} variant="destructive" id="no-forms">
          <.alert_title>{gettext("This event has no forms")}</.alert_title>
          <.alert_description>
            <p>{gettext("Ticket types must have a signup form. Create a form first.")}</p>
            <.link
              id="no-forms-create"
              navigate={~p"/admin/events/#{@event}/forms/new"}
              class="mt-2 inline-block font-medium underline"
            >
              {gettext("Create form")}
            </.link>
          </.alert_description>
        </.alert>

        <.input
          field={@form[:purchasable]}
          type="checkbox"
          label={FieldLabels.label(TicketType, :purchasable)}
          description={FieldLabels.description(TicketType, :purchasable)}
        />
        <.input
          field={@form[:release_time]}
          type="datetime-local"
          label={FieldLabels.label(TicketType, :release_time)}
          description={FieldLabels.description(TicketType, :release_time)}
        />
        <.input
          field={@form[:expire_time]}
          type="datetime-local"
          label={FieldLabels.label(TicketType, :expire_time)}
          description={FieldLabels.description(TicketType, :expire_time)}
        />

        <.input
          field={@form[:price]}
          type="number"
          min="0"
          label={FieldLabels.label(TicketType, :price)}
          description={FieldLabels.description(TicketType, :price)}
        />
        <.input
          field={@form[:purchase_limit]}
          type="number"
          min="1"
          label={FieldLabels.label(TicketType, :purchase_limit)}
          description={FieldLabels.description(TicketType, :purchase_limit)}
        />

        <.input
          :if={@event.ticket_batches != []}
          field={@form[:ticket_batch_id]}
          type="select"
          label={FieldLabels.label(TicketType, :ticket_batch)}
          options={options_for_batch(@event.ticket_batches)}
          prompt={gettext("Select a batch")}
        />

        <.alert :if={@event.ticket_batches == []} variant="destructive" id="no-batches">
          <.alert_title>{gettext("This event has no batches")}</.alert_title>
          <.alert_description>
            <p>{gettext("Ticket types must belong to a batch. Create a batch first.")}</p>
            <.link
              id="no-batches-create"
              patch={~p"/admin/events/#{@event}/tickets/batches/new"}
              class="mt-2 inline-block font-medium underline"
            >
              {gettext("Create batch")}
            </.link>
          </.alert_description>
        </.alert>

        <.input
          field={@form[:restricted]}
          type="checkbox"
          label={FieldLabels.label(TicketType, :restricted)}
          description={FieldLabels.description(TicketType, :restricted)}
        />

        <:actions>
          <div>
            <.button phx-disable-with={gettext("Saving...")}>
              {gettext("Save ticket type")}
            </.button>
            <.button
              :if={@action == :edit_ticket_type}
              type="button"
              phx-target={@myself}
              phx-click="delete"
              variant="destructive"
              phx-disable-with={gettext("Deleting...")}
              data-confirm={gettext("Are you sure?")}
            >
              {gettext("Delete ticket type")}
            </.button>
          </div>
        </:actions>
      </.simple_form>
    </div>
    """
  end

  @impl true
  def update(%{ticket_type: ticket_type} = assigns, socket) do
    changeset = Tickets.change_ticket_type(ticket_type)
    forms = Tiki.Forms.list_forms_for_event(assigns.event.id)

    {:ok,
     assign(socket, assigns)
     |> assign(:forms, forms)
     |> BilingualTranslation.init()
     |> assign(form: to_form(changeset))}
  end

  def handle_event("generate_translation", params, socket) do
    {:noreply, BilingualTranslation.start(socket, params, socket.assigns.form)}
  end

  @impl true
  def handle_event("validate", %{"ticket_type" => ticket_type_params}, socket) do
    {:noreply, validate(socket, ticket_type_params)}
  end

  def handle_event("save", %{"ticket_type" => ticket_type_params}, socket) do
    save_ticket_type(socket, socket.assigns.action, ticket_type_params)
  end

  def handle_event("delete", _, socket) do
    case Tickets.delete_ticket_type(socket.assigns.current_scope, socket.assigns.ticket_type) do
      {:ok, _} ->
        {:noreply,
         socket
         |> put_flash(:info, gettext("Ticket type deleted successfully"))
         |> push_navigate(to: return_path(socket.assigns.event))}

      {:error, :unauthorized} ->
        {:noreply, put_flash(socket, :error, gettext("You are not authorized to do that."))}
    end
  end

  @impl true
  def handle_async({:translation, _} = key, result, socket) do
    {:noreply, BilingualTranslation.finish(socket, key, result, socket.assigns.form, &validate/2)}
  end

  defp validate(socket, params) do
    changeset =
      socket.assigns.ticket_type
      |> Tickets.change_ticket_type(params)
      |> Map.put(:action, :validate)

    assign_form(socket, changeset)
  end

  defp save_ticket_type(socket, :edit_ticket_type, ticket_type_params) do
    case Tickets.update_ticket_type(
           socket.assigns.current_scope,
           socket.assigns.ticket_type,
           ticket_type_params
         ) do
      {:ok, _ticket_type} ->
        {:noreply,
         socket
         |> put_flash(:info, gettext("Ticket type updated successfully"))
         |> push_navigate(to: return_path(socket.assigns.event))}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign_form(socket, changeset)}

      {:error, :unauthorized} ->
        {:noreply, put_flash(socket, :error, gettext("You are not authorized to do that."))}
    end
  end

  defp save_ticket_type(socket, :new_ticket_type, ticket_type_params) do
    case Tickets.create_ticket_type(socket.assigns.current_scope, ticket_type_params) do
      {:ok, _ticket_type} ->
        {:noreply,
         socket
         |> put_flash(:info, gettext("Ticket type created successfully"))
         |> push_navigate(to: return_path(socket.assigns.event))}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign_form(socket, changeset)}

      {:error, :unauthorized} ->
        {:noreply, put_flash(socket, :error, gettext("You are not authorized to do that."))}
    end
  end

  defp return_path(event), do: ~p"/admin/events/#{event}/tickets"

  defp assign_form(socket, %Ecto.Changeset{} = changeset) do
    assign(socket, :form, to_form(changeset))
  end

  defp options_for_batch(batches),
    do: Enum.map(batches, fn batch -> {batch.name, batch.id} end)

  defp options_for_forms(forms) do
    Enum.map(forms, fn form -> {form.name, form.id} end)
  end

  defp title(:edit_ticket_type), do: gettext("Edit ticket type")
  defp title(:new_ticket_type), do: gettext("New ticket type")
end
