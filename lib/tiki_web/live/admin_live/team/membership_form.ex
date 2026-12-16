defmodule TikiWeb.AdminLive.Team.MembershipForm do
  alias Tiki.Teams.Membership
  use TikiWeb, :live_view

  alias Tiki.Teams
  alias Tiki.Teams.Membership

  @impl true
  def render(assigns) do
    ~H"""
    <.header>
      {@page_title}
      <:subtitle>{gettext("Add or edit memberships for your team.")}</:subtitle>
    </.header>

    <.simple_form for={@form} id="team-form" phx-change="validate" phx-submit="save">
      <.live_component
        id="user-select-component"
        module={TikiWeb.LiveComponents.SearchCombobox}
        list_fn={&search_users/2}
        map_fn={fn user -> {user.id, user.email} end}
        field={@form[:user_id]}
        label={gettext("User")}
        chosen={@form[:user_id].value}
        placeholder={
          Ecto.assoc_loaded?(@form.data.user) && @form[:user].value &&
            @form[:user].value.email
        }
      />
      <.input field={@form[:role]} type="select" label={gettext("Role")} options={[:admin, :member]} />
      <:actions>
        <.button phx-disable-with={gettext("Saving...")}>{gettext("Save")}</.button>
      </:actions>
    </.simple_form>

    <.back navigate={return_path(@return_to, @team.id)}>
      {gettext("Back")}
    </.back>
    """
  end

  @impl true
  def mount(%{"team_id" => id} = params, _session, socket) do
    %{current_user: user} = socket.assigns
    team = Tiki.Teams.get_team!(id)

    with :ok <- Tiki.Policy.authorize(:team_update, user, team) do
      {:ok,
       socket
       |> assign(:team, team)
       |> assign(:return_to, return_to(params["return_to"]))
       |> apply_action(socket.assigns.live_action, params)}
    else
      {:error, :unauthorized} ->
        {:ok,
         socket
         |> put_flash(:error, gettext("You are not authorized to do that."))
         |> redirect(to: ~p"/admin/team/members")}
    end
  end

  def mount(params, _session, socket) do
    %{current_user: user, current_team: team} = socket.assigns

    with :ok <- Tiki.Policy.authorize(:team_update, user, team) do
      {:ok,
       socket
       |> assign(:team, team)
       |> assign(:return_to, return_to(params["return_to"]))
       |> apply_action(socket.assigns.live_action, params)}
    else
      {:error, :unauthorized} ->
        {:ok,
         socket
         |> put_flash(:error, gettext("You are not authorized to do that."))
         |> redirect(to: ~p"/admin/team/members")}
    end
  end

  defp return_to("show"), do: "show"
  defp return_to(_), do: "index"

  defp apply_action(socket, :edit, %{"id" => id}) do
    membership = Teams.get_membership!(id)

    if membership.team_id != socket.assigns.team.id do
      socket
      |> put_flash(:error, gettext("You are not authorized to do that."))
      |> redirect(to: return_path(socket.assigns.return_to, socket.assigns.team.id))
    else
      socket
      |> assign(:page_title, "Edit Membership")
      |> assign(:membership, membership)
      |> assign(:form, to_form(Teams.change_membership(membership)))
      |> assign_breadcrumbs([
        {"Dashboard", ~p"/admin"},
        {"Team members", ~p"/admin/team/members"},
        {"Edit member", ""}
      ])
    end
  end

  defp apply_action(socket, :new, _params) do
    membership = %Membership{}

    socket
    |> assign(:page_title, gettext("New Membership"))
    |> assign(:membership, membership)
    |> assign(:form, to_form(Teams.change_membership(membership)))
    |> assign_breadcrumbs([
      {"Dashboard", ~p"/admin"},
      {"Team members", ~p"/admin/team/members"},
      {"New member", ~p"/admin/team/members/new"}
    ])
  end

  @impl true
  def handle_event("validate", %{"membership" => membership_params}, socket) do
    changeset = Teams.change_membership(socket.assigns.membership, membership_params)
    {:noreply, assign(socket, form: to_form(changeset, action: :validate))}
  end

  @impl true
  def handle_event("save", %{"membership" => membership_params}, socket) do
    membership_params = Map.put(membership_params, "team_id", socket.assigns.team.id)

    save_membership(socket, socket.assigns.live_action, membership_params)
  end

  defp save_membership(socket, :edit, membership_params) do
    case Teams.update_membership(
           socket.assigns.current_scope,
           socket.assigns.membership,
           membership_params
         ) do
      {:ok, membership} ->
        {:noreply,
         socket
         |> put_flash(:info, gettext("Membership updated successfully"))
         |> push_navigate(to: return_path(socket.assigns.return_to, membership.team_id))}

      {:error, :unauthorized} ->
        {:noreply,
         socket
         |> put_flash(:error, gettext("You are not authorized to do that."))
         |> push_navigate(to: ~p"/admin/team/members")}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign(socket, form: to_form(changeset))}
    end
  end

  defp save_membership(socket, :new, membership_params) do
    case Teams.create_membership(
           socket.assigns.current_scope,
           socket.assigns.team.id,
           membership_params
         ) do
      {:ok, membership} ->
        {:noreply,
         socket
         |> put_flash(:info, gettext("Membership created successfully"))
         |> push_navigate(to: return_path(socket.assigns.return_to, membership.team_id))}

      {:error, :unauthorized} ->
        {:noreply,
         socket
         |> put_flash(:error, gettext("You are not authorized to do that."))
         |> push_navigate(to: ~p"/admin/team/members")}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign(socket, form: to_form(changeset))}
    end
  end

  # Team admins add members from all users, which list_users/3 only shows site
  # admins. Until #87 replaces this with an exact email or KTH id lookup.
  defp search_users(%{"q" => term}, opts) when term != "",
    do: %{entries: term |> Tiki.Accounts.search_users() |> Enum.take(opts[:page_size])}

  defp search_users(_params, _opts), do: %{entries: []}

  defp return_path("index", _team_id), do: ~p"/admin/team/members"
  defp return_path("show", team_id), do: ~p"/admin/teams/#{team_id}"
end
