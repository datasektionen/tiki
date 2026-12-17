defmodule TikiWeb.AdminLive.Team.Index do
  use TikiWeb, :live_view

  alias Tiki.Teams

  @impl true
  def render(assigns) do
    ~H"""
    <.header>
      {gettext("All teams")}
      <:actions :if={Tiki.Policy.authorize?(:team_create, @current_user)}>
        <.link navigate={~p"/admin/teams/new"}>
          <.button>{gettext("New Team")}</.button>
        </.link>
      </:actions>
    </.header>

    <.table
      id="teams"
      rows={@streams.teams}
      row_click={fn {_id, team} -> JS.navigate(~p"/admin/teams/#{team}") end}
    >
      <:col :let={{_id, team}} label={gettext("Name")}>{team.name}</:col>
      <:action :let={{_id, team}} :if={@site_admin?}>
        <.link navigate={~p"/admin/teams/#{team}/edit"}>Edit</.link>
      </:action>
      <:action :let={{id, team}} :if={@site_admin?}>
        <.link
          phx-click={JS.push("delete", value: %{id: team.id}) |> hide("##{id}")}
          data-confirm={gettext("Are you sure?")}
        >
          Delete
        </.link>
      </:action>
    </.table>
    """
  end

  @impl true
  def mount(_params, _session, socket) do
    with :ok <- Tiki.Policy.authorize(:team_view_all, socket.assigns.current_user) do
      {:ok,
       socket
       |> assign(:page_title, gettext("All teams"))
       # Site-wide team actions (edit, delete) are for site admins; the
       # context checks each one again.
       |> assign(:site_admin?, Tiki.Policy.authorize?(:team_admin, socket.assigns.current_user))
       |> stream(:teams, Teams.list_teams())
       |> assign_breadcrumbs([
         {"Teams", ~p"/admin/teams"}
       ])}
    else
      {:error, :unauthorized} ->
        {:ok,
         socket
         |> put_flash(:error, gettext("You are not authorized to do that."))
         |> redirect(to: ~p"/admin")}
    end
  end

  @impl true
  def handle_event("delete", %{"id" => id}, socket) do
    team = Teams.get_team!(id)

    case Teams.delete_team(socket.assigns.current_scope, team) do
      {:ok, _} ->
        {:noreply, stream_delete(socket, :teams, team)}

      {:error, :unauthorized} ->
        {:noreply, put_flash(socket, :error, gettext("You are not authorized to do that."))}
    end
  end
end
