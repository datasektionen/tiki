defmodule TikiWeb.AdminLive.Users.Index do
  use TikiWeb, :live_view

  alias Tiki.Accounts

  import TikiWeb.Component.Sheet
  import TikiWeb.Component.Badge

  @page_size 50

  @impl Phoenix.LiveView
  def render(assigns) do
    ~H"""
    <.header>
      {gettext("Users")}
      <:subtitle>
        {gettext("Manage user accounts.")}
      </:subtitle>
      <:actions :if={@can_manage?}>
        <.link patch={~p"/admin/users/new?#{@params}"}>
          <.button>{gettext("New User")}</.button>
        </.link>
      </:actions>
    </.header>

    <.form for={%{}} id="search-form" phx-change="search" class="mb-6 max-w-md">
      <.input
        name="q"
        value={@params["q"]}
        type="search"
        phx-debounce="300"
        placeholder={gettext("Search by email, name...")}
      />
    </.form>

    <p id="user-count" data-count={@page.total_count} class="mb-2 text-xs text-muted-foreground">
      {ngettext("1 user", "%{formatted} users", @page.total_count,
        formatted: format_number(@page.total_count)
      )}
    </p>

    <div class="overflow-x-auto">
      <.table
        id="users"
        rows={@streams.users}
        row_click={fn {_id, user} -> JS.patch(~p"/admin/users/#{user.id}/edit?#{@params}") end}
      >
        <:col :let={{_id, user}} label={gettext("Email")}>{user.email}</:col>
        <:col :let={{_id, user}} label={gettext("Name")}>
          <%= if user.first_name || user.last_name do %>
            {[user.first_name, user.last_name] |> Enum.reject(&is_nil/1) |> Enum.join(" ")}
          <% end %>
        </:col>
        <:col :let={{_id, user}} label={gettext("KTH ID")}>{user.kth_id}</:col>
        <:col :let={{_id, user}} label={gettext("Status")}>
          <.badge :if={user.confirmed_at} variant="success">
            {gettext("Confirmed")}
          </.badge>
          <.badge :if={!user.confirmed_at} variant="warning">
            {gettext("Unconfirmed")}
          </.badge>
        </:col>
        <:col :let={{_id, user}} label={gettext("Created")}>
          {Calendar.strftime(user.inserted_at, "%Y-%m-%d")}
        </:col>

        <:action :let={{_id, user}}>
          <.link patch={~p"/admin/users/#{user.id}/edit?#{@params}"}>
            {if @can_manage?, do: gettext("Edit"), else: gettext("View")}
          </.link>
        </:action>
        <:empty>{gettext("No users")}</:empty>
      </.table>
    </div>

    <.pagination
      id="users-pagination"
      class="mt-4"
      page={@page}
      path={~p"/admin/users"}
      params={@params}
    />

    <.sheet :if={@live_action in [:edit, :new]} class="">
      <.sheet_content
        show
        id="user-form-sheet"
        side="right"
        class="w-full"
        on_cancel={JS.patch(~p"/admin/users?#{@params}")}
      >
        <.live_component
          id="user-form-component"
          module={TikiWeb.AdminLive.Users.FormComponent}
          user={@user}
          action={@live_action}
          current_user={@current_user}
          patch={~p"/admin/users?#{@params}"}
        />
      </.sheet_content>
    </.sheet>
    """
  end

  @impl Phoenix.LiveView
  def mount(_params, _session, socket) do
    with :ok <- Tiki.Policy.authorize(:tiki_view_all, socket.assigns.current_user) do
      {:ok,
       assign(
         socket,
         :can_manage?,
         Tiki.Policy.authorize?(:user_manage, socket.assigns.current_user)
       )}
    else
      {:error, :unauthorized} ->
        {:ok,
         socket
         |> put_flash(:error, gettext("You are not authorized to do that."))
         |> redirect(to: ~p"/admin")}
    end
  end

  @impl Phoenix.LiveView
  def handle_params(params, _session, socket) do
    {:noreply,
     socket
     |> assign_breadcrumbs([
       {"Dashboard", ~p"/admin"},
       {"Users", ~p"/admin/users"}
     ])
     |> apply_action(socket.assigns.live_action, params)}
  end

  def apply_action(socket, :index, params) do
    socket
    |> assign(:page_title, gettext("Users"))
    |> load_users(params)
  end

  def apply_action(socket, :new, params) do
    socket
    |> load_users(params)
    |> assign(:page_title, gettext("New User"))
    |> assign(:user, %Tiki.Accounts.User{})
  end

  def apply_action(socket, :edit, %{"id" => id} = params) do
    socket
    |> load_users(Map.delete(params, "id"))
    |> assign(
      :page_title,
      if(socket.assigns.can_manage?, do: gettext("Edit User"), else: gettext("User"))
    )
    |> assign(:user, Accounts.get_user!(id))
  end

  @impl true
  def handle_info({TikiWeb.AdminLive.Users.FormComponent, {:saved, user}}, socket) do
    {:noreply, stream_insert(socket, :users, user)}
  end

  @impl true
  def handle_event("search", params, socket) do
    # a new search starts on the first page
    params = params |> list_url_params() |> Map.delete("page")
    {:noreply, push_patch(socket, to: ~p"/admin/users?#{params}")}
  end

  defp load_users(socket, params) do
    params = list_url_params(params)
    page = Accounts.list_users(socket.assigns.current_scope, params, page_size: @page_size)

    socket
    |> assign(params: params)
    |> stream_page(:users, page)
  end
end
