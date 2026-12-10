defmodule TikiWeb.AdminLive.Forms.Index do
  use TikiWeb, :live_view

  alias Tiki.Forms
  alias Tiki.Localizer

  @impl Phoenix.LiveView
  def render(assigns) do
    ~H"""
    <.header>
      {gettext("Forms")}
      <:subtitle>
        {gettext("Manage forms for your event.")}
      </:subtitle>
      <:actions>
        <.link navigate={~p"/admin/events/#{@event}/forms/new"}>
          <.button>{gettext("New form")}</.button>
        </.link>
      </:actions>
    </.header>

    <.table id="forms" rows={@streams.forms}>
      <:col :let={{_id, form}} label={gettext("Name")}>{form.name}</:col>

      <:action :let={{_id, form}}>
        <.link navigate={~p"/admin/events/#{@event}/forms/#{form}/edit"}>
          {gettext("Edit")}
        </.link>
      </:action>
      <:action :let={{_id, form}}>
        <.link
          id={"delete-form-#{form.id}"}
          phx-click={JS.push("delete", value: %{id: form.id})}
          data-confirm={gettext("Are you sure?")}
        >
          {gettext("Delete")}
        </.link>
      </:action>
    </.table>
    """
  end

  @impl Phoenix.LiveView
  def mount(%{"event_id" => event_id}, _session, socket) do
    event = Tiki.Events.get_event!(event_id)

    with :ok <- Tiki.Policy.authorize(:event_view, socket.assigns.current_user, event) do
      forms = Forms.list_forms_for_event(event_id)

      {:ok,
       assign(socket, event: event)
       |> stream(:forms, forms)
       |> assign_breadcrumbs([
         {"Dashboard", ~p"/admin"},
         {"Events", ~p"/admin/events"},
         {Localizer.localize(event).name, ~p"/admin/events/#{event}"},
         {"Forms", ~p"/admin/events/#{event}/forms"}
       ])}
    else
      {:error, :unauthorized} ->
        {:ok,
         socket
         |> put_flash(:error, gettext("You are not authorized to do that."))
         |> redirect(to: ~p"/admin")}
    end
  end

  @impl Phoenix.LiveView
  def handle_event("delete", %{"id" => id}, socket) do
    # Forms.delete_form/2 authorizes against the form's own event, so a forged
    # id from another event is rejected there.
    form = Forms.get_form!(id)

    case Forms.delete_form(socket.assigns.current_scope, form) do
      {:ok, form} ->
        {:noreply, stream_delete(socket, :forms, form)}

      {:error, :unauthorized} ->
        {:noreply, put_flash(socket, :error, gettext("You are not authorized to do that."))}

      {:error, %Ecto.Changeset{errors: errors}} ->
        message =
          if Keyword.has_key?(errors, :responses),
            do: gettext("This form has responses and can't be deleted."),
            else: gettext("This form is used by one or more ticket types.")

        {:noreply, put_flash(socket, :error, message)}
    end
  end
end
