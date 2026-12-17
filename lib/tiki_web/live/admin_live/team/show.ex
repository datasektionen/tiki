defmodule TikiWeb.AdminLive.Team.Show do
  use TikiWeb, :live_view

  @impl Phoenix.LiveView
  def render(assigns) do
    ~H"""
    <.header>
      {@page_title}
      <:subtitle>{gettext("Manage memberships for your team.")}</:subtitle>
      <:actions :if={@can_update?}>
        <.link navigate={~p"/admin/teams/#{@team}/members/new?return_to=show"}>
          <.button>{gettext("Add member")}</.button>
        </.link>
      </:actions>
    </.header>

    <.table id="members" rows={@streams.members}>
      <:col :let={{_id, membership}} label={gettext("Name")}>{membership.user.full_name}</:col>
      <:col :let={{_id, membership}} label={gettext("Email")}>{membership.user.email}</:col>
      <:col :let={{_id, membership}} label={gettext("Role")}>{membership.role}</:col>

      <:action :let={{_id, membership}} :if={@can_update?}>
        <.link navigate={~p"/admin/teams/#{@team}/members/#{membership}/edit?return_to=show"}>
          {gettext("Edit")}
        </.link>
      </:action>
      <:action :let={{id, membership}} :if={@can_update?}>
        <.link
          phx-click={JS.push("delete", value: %{id: membership.id}) |> hide("##{id}")}
          data-confirm={gettext("Are you sure?")}
        >
          {gettext("Delete")}
        </.link>
      </:action>
    </.table>
    """
  end

  @impl Phoenix.LiveView
  def mount(%{"id" => id}, _session, socket) do
    user = socket.assigns.current_user
    team = Tiki.Teams.get_team!(id)

    with :ok <- Tiki.Policy.authorize(:team_read, user, team) do
      {:ok,
       socket
       |> assign(team: team)
       |> assign(:can_update?, Tiki.Policy.authorize?(:team_update, user, team))
       |> assign(:page_title, team.name)
       |> stream(:members, Tiki.Teams.get_members_for_team(team.id))
       |> assign_breadcrumbs([
         {"Teams", ~p"/admin/teams"},
         {team.name, ~p"/admin/teams/#{team.id}"}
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
    membership = Tiki.Teams.get_membership!(id)

    case Tiki.Teams.delete_membership(socket.assigns.current_scope, membership) do
      {:ok, _} ->
        {:noreply, stream_delete(socket, :members, membership)}

      {:error, :unauthorized} ->
        {:noreply, put_flash(socket, :error, gettext("You are not authorized to do that."))}
    end
  end
end
