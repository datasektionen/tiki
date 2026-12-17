defmodule TikiWeb.AdminLive.Team.Members do
  use TikiWeb, :live_view

  import TikiWeb.AdminLive.Team.MemberComponents

  @impl Phoenix.LiveView
  def mount(_params, _session, socket) do
    %{current_user: user, current_team: team} = socket.assigns

    with :ok <- Tiki.Policy.authorize(:team_read, user, team) do
      {:ok,
       socket
       |> assign(:allowed_update?, Tiki.Policy.authorize?(:team_update, user, team))
       |> assign(:team, team)
       |> assign(:members, Tiki.Teams.list_members(team))}
    else
      {:error, :unauthorized} ->
        {:ok,
         socket
         |> put_flash(:error, gettext("You are not authorized to do that."))
         |> redirect(to: ~p"/admin")}
    end
  end

  @impl Phoenix.LiveView
  def handle_params(_params, _url, socket) do
    {:noreply,
     assign_breadcrumbs(
       socket,
       [{"Dashboard", ~p"/admin"}, {"Team members", ~p"/admin/team/members"}]
     )}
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

  @impl Phoenix.LiveView
  def render(assigns) do
    ~H"""
    <.header>
      {@team.name}
      <:subtitle :if={@team.membership_source == :hive}><.hive_badge team={@team} /></:subtitle>
      <:actions :if={@allowed_update?}>
        <div class="flex gap-2">
          <.link navigate={~p"/admin/team/edit"}>
            <.button variant="outline">{gettext("Edit team")}</.button>
          </.link>
          <.link :if={@team.membership_source == :local} navigate={~p"/admin/team/members/new"}>
            <.button>{gettext("Add member")}</.button>
          </.link>
        </div>
      </:actions>
    </.header>

    <.members_table id="members" members={@members} source={@team.membership_source}>
      <:action :let={member} :if={@allowed_update? and @team.membership_source == :local}>
        <.link navigate={~p"/admin/team/members/#{member.membership}/edit"}>
          {gettext("Edit")}
        </.link>
      </:action>
      <:action :let={member} :if={@allowed_update? and @team.membership_source == :local}>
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
end
