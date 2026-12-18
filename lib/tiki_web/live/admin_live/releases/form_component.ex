defmodule TikiWeb.AdminLive.Releases.FormComponent do
  use TikiWeb, :live_component

  alias Tiki.Releases
  alias Tiki.Releases.Release
  alias TikiWeb.FieldLabels
  alias TikiWeb.BilingualTranslation

  @impl true
  def render(assigns) do
    ~H"""
    <div>
      <.header>
        {@title}
        <:subtitle>{gettext("Use this form to manage ticket releases")}</:subtitle>
      </.header>

      <.simple_form
        for={@form}
        id="release-form"
        phx-target={@myself}
        phx-change="validate"
        phx-submit="save"
      >
        <.bilingual_input
          field_en={@form[:name]}
          field_sv={@form[:name_sv]}
          type="text"
          label={gettext("Name")}
          type_context="ticket release name"
          target={@myself}
          translation={@translation}
        />

        <.input
          field={@form[:opens_at]}
          type="datetime-local"
          label={FieldLabels.label(Release, :opens_at)}
          description={FieldLabels.description(Release, :opens_at)}
        />
        <.input
          field={@form[:signup_window_minutes]}
          type="number"
          label={FieldLabels.label(Release, :signup_window_minutes)}
          default="10"
          description={FieldLabels.description(Release, :signup_window_minutes)}
        />

        <.input
          field={@form[:purchase_window_minutes]}
          type="number"
          label={FieldLabels.label(Release, :purchase_window_minutes)}
          default="30"
          description={FieldLabels.description(Release, :purchase_window_minutes)}
        />

        <.input
          field={@form[:max_tickets_per_order]}
          type="number"
          label={FieldLabels.label(Release, :max_tickets_per_order)}
          default={1}
        />

        <.input
          field={@form[:ticket_batch_id]}
          type="select"
          label={FieldLabels.label(Release, :ticket_batch)}
          options={options_for_batch(@event.ticket_batches)}
        />

        <:actions>
          <div class="flex flex-row gap-2">
            <.button phx-disable-with={gettext("Saving...")}>{gettext("Save release")}</.button>
            <%!-- <.button
              :if={@action == :edit}
              variant="destructive"
              navigate={~p"/admin/events/#{@release.event_id}/releases/#{@release}/delete"}
            >
              {gettext("Delete release")}
            </.button> --%>
          </div>
        </:actions>
      </.simple_form>
    </div>
    """
  end

  @impl true
  def update(%{release: release, action: action} = assigns, socket) do
    {:ok,
     socket
     |> assign(assigns)
     |> BilingualTranslation.init()
     |> apply_action(action, release)}
  end

  defp apply_action(socket, :new, release) do
    changeset = Releases.change_release(release)

    socket
    |> assign(title: gettext("New release"))
    |> assign_form(changeset)
  end

  defp apply_action(socket, existing, release) when existing in [:edit, :delete] do
    changeset = Releases.change_release(release)

    socket
    |> assign(title: gettext("Edit release"))
    |> assign_form(changeset)
  end

  @impl true
  def handle_event("validate", %{"release" => release_params}, socket) do
    {:noreply, validate(socket, release_params)}
  end

  def handle_event("save", %{"release" => release_params}, socket) do
    save_release(socket, socket.assigns.action, release_params)
  end

  def handle_event("generate_translation", params, socket) do
    {:noreply, BilingualTranslation.start(socket, params, socket.assigns.form)}
  end

  @impl true
  def handle_async({:translation, _} = key, result, socket) do
    {:noreply, BilingualTranslation.finish(socket, key, result, socket.assigns.form, &validate/2)}
  end

  defp validate(socket, params) do
    changeset =
      socket.assigns.release
      |> Releases.change_release(params)
      |> Map.put(:action, :validate)

    assign_form(socket, changeset)
  end

  defp save_release(socket, :edit, release_params) do
    case Releases.update_release(
           socket.assigns.current_scope,
           socket.assigns.release,
           release_params
         ) do
      {:ok, release} ->
        notify_parent({:saved, release})

        {:noreply,
         socket
         |> put_flash(:info, gettext("Release updated successfully"))
         |> push_navigate(to: ~p"/admin/events/#{socket.assigns.event}/releases")}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign_form(socket, changeset)}

      {:error, :unauthorized} ->
        {:noreply, put_flash(socket, :error, gettext("You are not authorized to do that."))}
    end
  end

  defp save_release(socket, :new, release_params) do
    case Releases.create_release(socket.assigns.current_scope, release_params) do
      {:ok, release} ->
        notify_parent({:saved, release})

        {:noreply,
         socket
         |> put_flash(:info, gettext("Release created successfully"))
         |> push_navigate(to: ~p"/admin/events/#{socket.assigns.event}/releases")}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign_form(socket, changeset)}

      {:error, :unauthorized} ->
        {:noreply, put_flash(socket, :error, gettext("You are not authorized to do that."))}
    end
  end

  defp assign_form(socket, %Ecto.Changeset{} = changeset) do
    assign(socket, :form, to_form(changeset))
  end

  defp options_for_batch(batches),
    do: Enum.map(batches, fn batch -> {batch.name, batch.id} end)

  defp notify_parent(msg), do: send(self(), {__MODULE__, msg})
end
