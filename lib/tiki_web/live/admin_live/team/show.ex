defmodule TikiWeb.AdminLive.Team.Show do
  use TikiWeb, :live_view

  import TikiWeb.AdminLive.Team.MemberComponents

  @impl Phoenix.LiveView
  def render(assigns) do
    ~H"""
    <.header>
      {@team.name}
      <:subtitle :if={@team.membership_source == :hive}><.hive_badge team={@team} /></:subtitle>
      <:actions :if={@can_update?}>
        <div class="flex gap-2">
          <.link navigate={~p"/admin/teams/#{@team}/edit"}>
            <.button variant="outline">{gettext("Edit team")}</.button>
          </.link>
          <.link
            :if={@team.membership_source == :local}
            navigate={~p"/admin/teams/#{@team}/members/new?return_to=show"}
          >
            <.button>{gettext("Add member")}</.button>
          </.link>
        </div>
      </:actions>
    </.header>

    <.members_table id="members" members={@members} source={@team.membership_source}>
      <:action :let={member} :if={@can_update? and @team.membership_source == :local}>
        <.link navigate={~p"/admin/teams/#{@team}/members/#{member.membership}/edit?return_to=show"}>
          {gettext("Edit")}
        </.link>
      </:action>
      <:action :let={member} :if={@can_update? and @team.membership_source == :local}>
        <.link
          phx-click={JS.push("delete", value: %{id: member.membership.id})}
          data-confirm={gettext("Are you sure?")}
        >
          {gettext("Delete")}
        </.link>
      </:action>
    </.members_table>
    """
  end

  @impl Phoenix.LiveView
  def mount(%{"id" => id}, _session, socket) do
    user = socket.assigns.current_user
    team = Tiki.Teams.get_team!(id)

    with :ok <- Tiki.Policy.authorize(:team_read, user, team) do
      {:ok,
       socket
       |> assign(:team, team)
       |> assign(:page_title, team.name)
       |> assign(:can_update?, Tiki.Policy.authorize?(:team_update, user, team))
       |> assign(:members, Tiki.Teams.list_members(team))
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
        {:noreply, assign(socket, :members, Tiki.Teams.list_members(socket.assigns.team))}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, gettext("You are not authorized to do that."))}
    end
  end
end
