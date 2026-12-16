defmodule TikiWeb.AdminLive.Event.FormComponent do
  use TikiWeb, :live_component

  alias Tiki.Events
  alias Tiki.Events.Event
  alias TikiWeb.FieldLabels
  alias TikiWeb.BilingualTranslation

  @impl true
  def render(assigns) do
    ~H"""
    <div>
      <.header>
        {@title}
        <:subtitle>{gettext("Use this form to manage events")}</:subtitle>
      </.header>

      <.simple_form
        for={@form}
        id="event-form"
        phx-target={@myself}
        phx-change="validate"
        phx-submit="save"
      >
        <.bilingual_input
          field_en={@form[:name]}
          field_sv={@form[:name_sv]}
          type="text"
          label={gettext("Name")}
          type_context="event title"
          target={@myself}
          translation={@translation}
        />
        <.bilingual_input
          field_en={@form[:description]}
          field_sv={@form[:description_sv]}
          type="textarea"
          label={gettext("Description")}
          type_context="event description"
          target={@myself}
          translation={@translation}
        />

        <.input
          field={@form[:is_hidden]}
          type="checkbox"
          label={FieldLabels.label(Event, :is_hidden)}
          description={FieldLabels.description(Event, :is_hidden)}
        />

        <.input
          :if={@action == :edit}
          field={@form[:default_form_id]}
          type="select"
          label={FieldLabels.label(Event, :default_form)}
          options={options_for_forms(@forms)}
          placeholder={gettext("Select a form")}
        />
        <.input
          field={@form[:max_order_size]}
          type="number"
          min="1"
          label={FieldLabels.label(Event, :max_order_size)}
          description={FieldLabels.description(Event, :max_order_size)}
        />

        <.input
          field={@form[:start_time]}
          type="datetime-local"
          label={FieldLabels.label(Event, :start_time)}
          description={FieldLabels.description(Event, :start_time)}
        />

        <.input
          field={@form[:end_time]}
          type="datetime-local"
          label={FieldLabels.label(Event, :end_time)}
          description={FieldLabels.description(Event, :end_time)}
        />

        <.input field={@form[:location]} type="text" label={FieldLabels.label(Event, :location)} />

        <.image_upload
          upload={@uploads.photo}
          field={@form[:image_url]}
          label={FieldLabels.label(Event, :image_url)}
        />

        <:actions>
          <div class="flex flex-row gap-2">
            <.button phx-disable-with={gettext("Saving...")}>{gettext("Save event")}</.button>
            <.button
              :if={@id != "new"}
              variant="destructive"
              navigate={~p"/admin/events/#{@event}/delete"}
            >
              {gettext("Delete event")}
            </.button>
          </div>
        </:actions>
      </.simple_form>
    </div>
    """
  end

  @impl true
  def update(%{event: event, action: action} = assigns, socket) do
    {:ok,
     socket
     |> assign(assigns)
     |> BilingualTranslation.init()
     |> apply_action(action, event)
     |> allow_upload(
       :photo,
       accept: ~w[.png .jpeg .jpg],
       max_entries: 1,
       auto_upload: true,
       external: &presign_upload/2
     )}
  end

  defp apply_action(socket, :new, event) do
    changeset = Events.change_event(event)

    socket
    |> assign(:forms, [])
    |> assign_form(changeset)
  end

  defp apply_action(socket, existing, event) when existing in [:edit, :delete] do
    changeset = Events.change_event(event)
    forms = Tiki.Forms.list_forms_for_event(event.id)

    socket
    |> assign(:forms, forms)
    |> assign_form(changeset)
  end

  @impl true
  def handle_event("validate", %{"event" => event_params}, socket) do
    {:noreply, validate(socket, event_params)}
  end

  def handle_event("save", %{"event" => event_params}, socket) do
    event_params =
      Map.put(event_params, "team_id", socket.assigns.current_team.id)
      |> put_image_url(socket)

    save_event(socket, socket.assigns.action, event_params)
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
      socket.assigns.event
      |> Events.change_event(params)
      |> Map.put(:action, :validate)

    assign_form(socket, changeset)
  end

  defp save_event(socket, :edit, event_params) do
    case Events.update_event(socket.assigns.event, event_params) do
      {:ok, event} ->
        notify_parent({:saved, event})

        {:noreply,
         socket
         |> put_flash(:info, gettext("Event updated successfully"))
         |> push_navigate(to: ~p"/admin/events/#{event}")}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign_form(socket, changeset)}
    end
  end

  defp save_event(socket, :new, event_params) do
    case Events.create_event(event_params) do
      {:ok, event} ->
        notify_parent({:saved, event})

        {:noreply,
         socket
         |> put_flash(:info, gettext("Event created successfully"))
         |> push_navigate(to: ~p"/admin/events/#{event}")}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign_form(socket, changeset)}
    end
  end

  defp put_image_url(params, socket) do
    {completed, []} = uploaded_entries(socket, :photo)

    case completed do
      [] -> params
      [image | _] -> Map.put(params, "image_url", "uploads/#{image.uuid}")
    end
  end

  defp assign_form(socket, %Ecto.Changeset{} = changeset) do
    assign(socket, :form, to_form(changeset))
  end

  defp options_for_forms(forms) do
    Enum.map(forms, fn form -> {form.name, form.id} end)
  end

  defp notify_parent(msg), do: send(self(), {__MODULE__, msg})

  defp presign_upload(entry, socket) do
    form = Tiki.S3.presign_form(entry)

    meta = %{
      uploader: "S3",
      key: "uploads/#{entry.uuid}",
      url: form.url,
      fields: Map.new(form.fields)
    }

    {:ok, meta, socket}
  end
end
