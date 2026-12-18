defmodule TikiWeb.AdminLive.Event.Index do
  use TikiWeb, :live_view

  alias Tiki.Events
  import TikiWeb.Component.Card
  import TikiWeb.Component.DropdownMenu
  import TikiWeb.Component.Menu

  alias Tiki.Localizer

  @page_size 50

  @impl Phoenix.LiveView
  def mount(_params, _session, socket) do
    %{current_user: user, current_team: team} = socket.assigns

    with :ok <- Tiki.Policy.authorize(:event_view, user, team) do
      {:ok,
       socket
       |> assign(:page_title, gettext("Events"))
       |> assign_breadcrumbs([
         {"Dashboard", ~p"/admin"},
         {"Events", ~p"/admin/events"}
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
  def handle_params(params, _url, socket) do
    params = list_url_params(params)

    page =
      Events.list_team_events(socket.assigns.current_scope, params, page_size: @page_size)

    {:noreply,
     socket
     |> assign(:params, params)
     |> stream_page(:events, %{page | entries: Localizer.localize(page.entries)})}
  end

  # a new search starts on the first page
  @impl Phoenix.LiveView
  def handle_event("filter", params, socket) do
    params = params |> list_url_params() |> Map.delete("page")
    {:noreply, push_patch(socket, to: ~p"/admin/events?#{params}")}
  end

  @impl Phoenix.LiveView
  def render(assigns) do
    ~H"""
    <div class="grid gap-4 sm:grid-cols-6">
      <.card_title class="sm:col-span-6">
        {gettext("All events")}
      </.card_title>

      <div class="flex flex-row items-center gap-2 sm:col-span-6">
        <.form for={%{}} id="event-search" phx-change="filter" class="max-w-xl flex-1">
          <.leading_logo_input
            name="q"
            value={@params["q"]}
            type="text"
            phx-debounce="300"
            placeholder={gettext("Search events")}
          />
        </.form>

        <.dropdown_menu id="event-actions" class="ml-auto">
          <.dropdown_menu_trigger>
            <.button
              variant="outline"
              size="icon"
              class="inline-block"
              aria-label={gettext("Actions")}
            >
              <.icon name="hero-ellipsis-horizontal" class="size-4" />
            </.button>
          </.dropdown_menu_trigger>
          <.dropdown_menu_content align="end">
            <.menu class="w-48">
              <.link navigate={~p"/admin/events/new"}>
                <.menu_item>
                  <.icon name="hero-plus-circle" class="mr-2 size-4" />
                  {gettext("New event")}
                </.menu_item>
              </.link>
              <.link navigate={~p"/admin/events/import"}>
                <.menu_item>
                  <.icon name="hero-arrow-down-on-square" class="mr-2 size-4" />{gettext(
                    "Import event"
                  )}
                </.menu_item>
              </.link>
            </.menu>
          </.dropdown_menu_content>
        </.dropdown_menu>
      </div>

      <p
        id="event-count"
        data-count={@page.total_count}
        class="-mb-2 text-xs text-muted-foreground sm:col-span-6"
      >
        {ngettext("1 event", "%{formatted} events", @page.total_count,
          formatted: format_number(@page.total_count)
        )}
      </p>

      <.card class="sm:col-span-6">
        <.table
          id="events"
          rows={@streams.events}
          row_click={fn {_id, event} -> JS.navigate(~p"/admin/events/#{event}") end}
        >
          <:col :let={{_id, event}} label={gettext("Name")}>{event.name}</:col>
          <:col :let={{_id, event}} label={gettext("Location")}>{event.location}</:col>
          <:col :let={{_id, event}} label={gettext("Date")}>
            {Calendar.strftime(event.start_time, "%Y-%m-%d")}
          </:col>
          <:empty>{gettext("No events")}</:empty>
        </.table>
      </.card>

      <.pagination
        id="events-pagination"
        class="sm:col-span-6"
        page={@page}
        path={~p"/admin/events"}
        params={@params}
      />
    </div>
    """
  end
end
