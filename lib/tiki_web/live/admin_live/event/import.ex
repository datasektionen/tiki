defmodule TikiWeb.AdminLive.Event.Import do
  @moduledoc """
  Imports an event spec (see `Tiki.EventSpecs`) as a new event in the
  current team: paste or upload the JSON, optionally move it to a new start
  date, preview what will be created, then create it.

  The `:duplicate` action prefills the spec with the export of the event in
  the URL.
  """
  use TikiWeb, :live_view

  import TikiWeb.Component.Alert
  import TikiWeb.AdminLive.Event.ImportPreview, only: [preview: 1]

  alias Tiki.EventSpecs

  @impl Phoenix.LiveView
  def mount(_params, _session, socket) do
    %{current_team: team, current_user: user} = socket.assigns

    with :ok <- Tiki.Policy.authorize(:event_create, user, team),
         {:ok, source, spec} <- source(socket.assigns.current_scope, socket.assigns.live_action) do
      {:ok,
       socket
       |> assign(source: source)
       |> assign_page(source)
       |> assign_form(%{"spec" => spec, "start_date" => ""})
       |> allow_upload(:spec_file,
         accept: ~w(.json),
         max_entries: 1,
         max_file_size: 1_000_000,
         auto_upload: true,
         progress: &handle_progress/3
       )}
    else
      {:error, :unauthorized} ->
        {:ok,
         socket
         |> put_flash(:error, gettext("You are not authorized to do that."))
         |> redirect(to: ~p"/admin/events")}
    end
  end

  defp source(_scope, :new), do: {:ok, nil, ""}

  # The event in the URL, put in the scope by UserAuth. Export authorizes it.
  defp source(%{event: event} = scope, :duplicate) do
    with {:ok, spec} <- EventSpecs.export(scope, event),
         do: {:ok, event, EventSpecs.to_json(spec)}
  end

  defp assign_page(socket, nil) do
    socket
    |> assign(page_title: gettext("Import event"))
    |> assign_breadcrumbs([
      {"Dashboard", ~p"/admin"},
      {"Events", ~p"/admin/events"},
      {"Import event", ~p"/admin/events/import"}
    ])
  end

  defp assign_page(socket, event) do
    socket
    |> assign(page_title: gettext("Duplicate event"))
    |> assign_breadcrumbs([
      {"Dashboard", ~p"/admin"},
      {"Events", ~p"/admin/events"},
      {event.name, ~p"/admin/events/#{event}"},
      {"Duplicate", ~p"/admin/events/#{event}/duplicate"}
    ])
  end

  # A new spec or start date invalidates the preview.
  defp assign_form(socket, params) do
    assign(socket,
      form: to_form(params, as: :import),
      preview: nil,
      errors: [],
      selected: nil
    )
  end

  defp handle_progress(:spec_file, entry, socket) do
    if entry.done? do
      spec = consume_uploaded_entry(socket, entry, fn %{path: path} -> File.read(path) end)

      # Rendering invalid UTF-8 would crash the LiveView, so it never reaches the form.
      spec = String.replace_prefix(spec, "﻿", "")

      if String.valid?(spec) do
        {:noreply, assign_form(socket, %{socket.assigns.form.params | "spec" => spec})}
      else
        error = {"", {dgettext_noop("errors", "is not UTF-8 encoded text"), []}}
        {:noreply, assign(socket, preview: nil, errors: [error])}
      end
    else
      {:noreply, socket}
    end
  end

  @impl Phoenix.LiveView
  def handle_event("validate", %{"import" => params}, socket) do
    {:noreply, assign_form(socket, params)}
  end

  def handle_event("preview", %{"import" => params}, socket) do
    socket = assign_form(socket, params)

    with {:ok, opts} <- parse_opts(params),
         {:ok, preview} <- EventSpecs.preview(socket.assigns.current_scope, params["spec"], opts) do
      {:noreply, assign(socket, preview: preview)}
    else
      {:error, errors} -> {:noreply, assign(socket, errors: errors)}
    end
  end

  def handle_event("select", %{"path" => path}, socket) do
    {:noreply, assign(socket, selected: path)}
  end

  # The previewed spec has its promo codes and times resolved, so it creates
  # exactly what was previewed.
  def handle_event("create", _params, %{assigns: %{preview: %{spec: spec}}} = socket) do
    case EventSpecs.create_event(socket.assigns.current_scope, spec) do
      {:ok, event} ->
        {:noreply,
         socket
         |> put_flash(:info, gettext("Event imported. It is hidden until you publish it."))
         |> push_navigate(to: ~p"/admin/events/#{event}")}

      {:error, errors} ->
        {:noreply, assign(socket, preview: nil, errors: errors)}
    end
  end

  # The spec changed after it was previewed (a validate arrived first).
  def handle_event("create", _params, socket) do
    {:noreply, put_flash(socket, :error, gettext("Preview the spec again before creating it."))}
  end

  defp parse_opts(%{"start_date" => date}) when date not in [nil, ""] do
    case Date.from_iso8601(date) do
      {:ok, date} -> {:ok, start_date: date}
      {:error, _} -> {:error, [{"start_date", {dgettext_noop("errors", "is not a date"), []}}]}
    end
  end

  defp parse_opts(_params), do: {:ok, []}

  @impl Phoenix.LiveView
  def render(assigns) do
    ~H"""
    <.header :if={@source}>
      {gettext("Duplicate %{name}", name: @source.name)}
      <:subtitle>
        {gettext(
          "Creates a new, hidden event with the same setup: details, forms, tickets, releases and promo codes. Attendees and orders are not copied."
        )}
      </:subtitle>
    </.header>
    <.header :if={!@source}>
      {gettext("Import event")}
      <:subtitle>
        {gettext(
          "Create a new event from an event spec: a JSON file exported from another event, or written by hand, a script or an LLM."
        )}
        <.link href={~p"/api/schemas/event-spec.json"} target="_blank" class="underline">
          {gettext("JSON Schema")}
        </.link>
      </:subtitle>
    </.header>

    <div class="flex flex-col gap-6">
      <.form
        for={@form}
        id="import-form"
        phx-change="validate"
        phx-submit="preview"
        class="flex flex-col gap-4"
      >
        <%= if @source do %>
          <.start_date field={@form[:start_date]} />
          <%!-- open is toggled client side; keep it across re-renders --%>
          <details
            id="spec-details"
            class="text-sm"
            phx-mounted={JS.ignore_attributes(["open"])}
          >
            <summary class="cursor-pointer text-muted-foreground">
              {gettext("Advanced: edit the spec")}
            </summary>
            <div class="mt-4">
              <.spec_input field={@form[:spec]} />
            </div>
          </details>
        <% else %>
          <.spec_input field={@form[:spec]} />
          <div class="flex items-center gap-2 text-sm text-muted-foreground">
            <label for={@uploads.spec_file.ref}>{gettext("Or upload a .json file:")}</label>
            <.live_file_input upload={@uploads.spec_file} />
          </div>
          <.error :for={err <- upload_errors(@uploads.spec_file)}>
            {upload_error(err)}
          </.error>
          <.start_date field={@form[:start_date]} />
        <% end %>

        <div>
          <.button type="submit" id="preview-button" phx-disable-with={gettext("Checking...")}>
            {gettext("Preview")}
          </.button>
        </div>
      </.form>

      <.alert :if={@errors != []} variant="destructive" id="import-errors">
        <.alert_title>{gettext("The spec has errors. Nothing was created.")}</.alert_title>
        <.alert_description>
          <.problem_list problems={@errors} />
        </.alert_description>
      </.alert>

      <.preview :if={@preview} preview={@preview} selected={@selected} />
    </div>
    """
  end

  attr :field, Phoenix.HTML.FormField, required: true

  defp spec_input(assigns) do
    ~H"""
    <.input
      field={@field}
      type="textarea"
      label={gettext("Event spec")}
      rows="16"
      placeholder={~s({"version": 1, "event": {...}, "batches": [...]})}
      phx-debounce="500"
    />
    """
  end

  attr :field, Phoenix.HTML.FormField, required: true

  defp start_date(assigns) do
    ~H"""
    <.input
      field={@field}
      type="date"
      label={gettext("New start date (optional)")}
      description={
        gettext("Moves every time in the spec by the same number of days, keeping the time of day.")
      }
    />
    """
  end

  attr :problems, :list, required: true

  defp problem_list(assigns) do
    ~H"""
    <ul class="mt-2 list-disc pl-4">
      <li :for={{path, message} <- @problems}>
        <code :if={path != ""} class="text-xs">{path}</code> {translate_error(message)}
      </li>
    </ul>
    """
  end

  defp upload_error(:too_large), do: gettext("The file is too large")
  defp upload_error(:not_accepted), do: gettext("Only .json files are accepted")
  defp upload_error(:too_many_files), do: gettext("Upload one file at a time")
  defp upload_error(_), do: gettext("The upload failed")
end
