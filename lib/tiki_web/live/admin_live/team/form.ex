defmodule TikiWeb.AdminLive.Team.Form do
  use TikiWeb, :live_view

  alias Tiki.Teams
  alias Tiki.Teams.Team

  import TikiWeb.Component.Card
  import TikiWeb.AdminLive.Team.MemberComponents, only: [member_name: 1]

  @impl true
  def render(assigns) do
    ~H"""
    <.header>
      {@page_title}
      <:subtitle>{gettext("Manage public information about your team.")}</:subtitle>
    </.header>

    <.simple_form for={@form} id="team-form" phx-change="validate" phx-submit="save">
      <.input field={@form[:name]} type="text" label={gettext("Name")} />
      <div
        :if={Tiki.Policy.authorize?(:team_admin, @current_user, @team)}
        id="hive-fields"
        class="space-y-4"
      >
        <.input
          field={@form[:membership_source]}
          type="select"
          label={gettext("Members")}
          options={[{gettext("Managed in Tiki"), :local}, {gettext("From Hive"), :hive}]}
        />
        <p
          :if={source_changed?(@form, @team)}
          id="source-warning"
          class="flex gap-3 text-sm/6 text-warning"
        >
          <.icon name="hero-exclamation-triangle-mini" class="mt-0.5 size-5 flex-none" />
          {gettext("Current members are removed when you save.")}
        </p>
        <div>
          <.input
            field={@form[:slug]}
            type="text"
            label={gettext("Slug")}
          />
          <p class="mt-2 text-sm text-muted-foreground">
            {gettext("Matches groups and permissions in")}
            <.link href={hive_web_url()} target="_blank" class="underline underline-offset-4">
              Hive
            </.link>
          </p>
        </div>
        <div class="flex flex-col gap-2">
          <.button
            id="preview-hive"
            type="button"
            variant="outline"
            class="self-start"
            phx-click="preview_hive"
          >
            {gettext("Preview Hive members")}
          </.button>
          <.card :if={@hive_preview} id="hive-preview">
            <p class="px-6 pt-4 pb-2 text-sm text-muted-foreground">
              {gettext("Looked up in Hive:")}
              <span class="font-mono">#tiki:team-member:{@form[:slug].value}</span>
              {gettext("and")}
              <span class="font-mono">$tiki:team-admin:{@form[:slug].value}</span>
            </p>
            <.card_content class="pb-4">
              <%= case @hive_preview do %>
                <% {:ok, members} -> %>
                  <p class="pb-2 text-sm font-medium">
                    {ngettext("1 member from Hive", "%{count} members from Hive", length(members))}
                  </p>
                  <ul class="divide-y text-sm">
                    <li
                      :for={member <- members}
                      id={"hive-preview-#{(member.user && member.user.id) || member.kth_id}"}
                      class="flex justify-between py-2"
                    >
                      <.member_name id={"hive-preview-kth-id-#{member.kth_id}"} member={member} />
                      <span class="text-muted-foreground">{member.role}</span>
                    </li>
                  </ul>
                <% {:error, _} -> %>
                  <p class="inline-flex items-center gap-1 text-sm text-destructive">
                    <.icon name="hero-exclamation-triangle" class="size-4" />
                    <span>{gettext("Hive could not be reached")}</span>
                  </p>
              <% end %>
            </.card_content>
          </.card>
        </div>
      </div>
      <.input field={@form[:contact_email]} type="text" label={gettext("Contact email")} />
      <.input field={@form[:description]} type="textarea" label={gettext("Description")} />
      <.image_upload
        upload={@uploads.logo}
        field={@form[:logo_url]}
        label={gettext("Team logo")}
      />

      <:actions>
        <.button
          phx-disable-with={gettext("Saving...")}
          data-confirm={source_changed?(@form, @team) && gettext("Current members will be removed.")}
        >
          {gettext("Save team")}
        </.button>
      </:actions>
    </.simple_form>

    <.back navigate={@return_to}>Back</.back>
    """
  end

  @impl true
  def mount(params, _session, socket) do
    {:ok,
     socket
     |> allow_upload(
       :logo,
       accept: ~w[.png .jpeg .jpg],
       max_entries: 1,
       auto_upload: true,
       external: &presign_upload/2
     )
     |> assign(:hive_preview, nil)
     |> apply_action(socket.assigns.live_action, params)}
  end

  defp apply_action(socket, :edit, %{"id" => id}) do
    team = Teams.get_team!(id)

    with :ok <- Tiki.Policy.authorize(:team_update, socket.assigns.current_user, team) do
      socket
      |> assign(:page_title, gettext("Edit team"))
      |> assign(:return_to, ~p"/admin/teams/")
      |> assign(:team, team)
      |> assign(:form, to_form(Teams.change_team(team)))
      |> assign_breadcrumbs([
        {"Teams", ~p"/admin/teams"},
        {"Edit team", ~p"/admin/teams/#{team}/edit"}
      ])
    else
      {:error, :unauthorized} ->
        socket
        |> put_flash(:error, gettext("You are not authorized to do that."))
        |> redirect(to: ~p"/admin/teams")
    end
  end

  defp apply_action(socket, :manager_edit, _params) do
    team = Teams.get_team!(socket.assigns.current_team.id)

    with :ok <- Tiki.Policy.authorize(:team_update, socket.assigns.current_user, team) do
      socket
      |> assign(:page_title, gettext("Edit team"))
      |> assign(:team, team)
      |> assign(:return_to, ~p"/admin/")
      |> assign(:form, to_form(Teams.change_team(team)))
      |> assign_breadcrumbs([{"Dashboard", ~p"/admin"}, {"Edit team", ~p"/admin/team/edit"}])
    else
      {:error, :unauthorized} ->
        socket
        |> put_flash(:error, gettext("You are not authorized to do that."))
        |> redirect(to: ~p"/admin")
    end
  end

  defp apply_action(socket, :new, _params) do
    with :ok <- Tiki.Policy.authorize(:team_create, socket.assigns.current_user) do
      team = %Team{}

      socket
      |> assign(:page_title, gettext("New Team"))
      |> assign(:team, team)
      |> assign(:return_to, ~p"/admin/teams/")
      |> assign(:form, to_form(Teams.change_team(team)))
      |> assign_breadcrumbs([
        {"Teams", ~p"/admin/teams"},
        {"New team", ~p"/admin/teams/new"}
      ])
    else
      {:error, :unauthorized} ->
        socket
        |> put_flash(:error, gettext("You are not authorized to do that."))
        |> redirect(to: ~p"/admin/teams")
    end
  end

  @impl true
  def handle_event("validate", %{"team" => team_params}, socket) do
    changeset = Teams.change_team(socket.assigns.team, team_params)

    # A preview is for the slug it was made with.
    preview =
      if team_params["slug"] == socket.assigns.form[:slug].value,
        do: socket.assigns.hive_preview

    {:noreply, assign(socket, form: to_form(changeset, action: :validate), hive_preview: preview)}
  end

  def handle_event("preview_hive", _params, socket) do
    %{current_user: user, team: team, form: form} = socket.assigns

    if Tiki.Policy.authorize?(:team_admin, user, team) do
      preview = Teams.list_hive_members(%Team{slug: form[:slug].value})
      {:noreply, assign(socket, :hive_preview, preview)}
    else
      {:noreply, socket}
    end
  end

  def handle_event("save", %{"team" => team_params}, socket) do
    team_params = put_image_url(team_params, socket)
    save_team(socket, socket.assigns.live_action, team_params)
  end

  defp save_team(socket, action, team_params) when action in [:edit, :manager_edit] do
    case Teams.update_team(socket.assigns.current_scope, socket.assigns.team, team_params) do
      {:ok, _team} ->
        {:noreply,
         socket
         |> put_flash(:info, gettext("Team updated successfully"))
         |> push_navigate(to: socket.assigns.return_to)}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign(socket, form: to_form(changeset))}

      {:error, :unauthorized} ->
        {:noreply, put_flash(socket, :error, gettext("You are not authorized to do that."))}
    end
  end

  defp save_team(socket, :new, team_params) do
    case Teams.create_team(team_params, members: [socket.assigns.current_user.id]) do
      {:ok, _team} ->
        {:noreply,
         socket
         |> put_flash(:info, gettext("Team created successfully"))
         |> push_navigate(to: socket.assigns.return_to)}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign(socket, form: to_form(changeset))}
    end
  end

  defp hive_web_url do
    Tiki.Hive.hive_url()
    |> URI.parse()
    |> Map.put(:path, nil)
    |> URI.to_string()
  end

  # Saving an existing team with another member source removes its members.
  defp source_changed?(form, team),
    do: team.id && to_string(form[:membership_source].value) != to_string(team.membership_source)

  defp put_image_url(params, socket) do
    {completed, []} = uploaded_entries(socket, :logo)

    case completed do
      [] -> params
      [image | _] -> Map.put(params, "logo_url", "uploads/#{image.uuid}")
    end
  end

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
