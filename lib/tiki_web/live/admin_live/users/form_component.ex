defmodule TikiWeb.AdminLive.Users.FormComponent do
  use TikiWeb, :live_component

  alias Tiki.Accounts
  require Logger

  @impl true
  def render(assigns) do
    ~H"""
    <div>
      <.header>
        {title(@action, @can_manage?)}
        <:subtitle>
          <%= cond do %>
            <% @action == :edit and not @can_manage? -> %>
              {@user.email}
            <% @action == :edit -> %>
              {gettext("Edit user details for %{email}", email: @user.email)}
            <% true -> %>
              {gettext("Create a new user account")}
          <% end %>
        </:subtitle>
      </.header>

      <.simple_form
        for={@form}
        id="user-form"
        phx-target={@myself}
        phx-change="validate"
        phx-submit="save"
      >
        <.input field={@form[:email]} type="email" label={gettext("Email")} required />
        <.input field={@form[:first_name]} type="text" label={gettext("First Name")} />
        <.input field={@form[:last_name]} type="text" label={gettext("Last Name")} />
        <.input field={@form[:kth_id]} type="text" label={gettext("KTH ID")} />
        <.input field={@form[:year_tag]} type="text" label={gettext("Year Tag")} />
        <.input
          field={@form[:locale]}
          type="select"
          label={gettext("Locale")}
          options={[
            {"English", "en"},
            {"Swedish", "sv"}
          ]}
        />
        <.input
          field={@form[:confirmed_at]}
          type="naive-datetime-utc"
          label={gettext("Confirmed At")}
          description={gettext("Leave empty for unconfirmed accounts")}
        />

        <div :if={is_list(@user.memberships)} class="mt-4">
          <div class="mt-4">
            <label class="text-sm leading-none font-medium">
              {gettext("Teams")}
            </label>
            <div class="mt-1">
              <div :for={membership <- @user.memberships || []} class="mt-2 flex items-center gap-2">
                <span class="text-sm">{membership.team.name}</span>
                <span class="text-xs text-muted-foreground">({membership.role})</span>
              </div>
              <div
                :if={@user.memberships == [] || @user.memberships == nil}
                class="mt-1 text-sm text-muted-foreground"
              >
                {gettext("No team memberships")}
              </div>
              <p class="mt-1 text-xs text-muted-foreground">
                {gettext("Team memberships must be managed from the Teams section")}
              </p>
            </div>
          </div>
        </div>

        <div :if={@can_manage?} class="flex flex-row gap-4">
          <div :if={@action == :edit}>
            <.button
              type="button"
              phx-click="delete_user"
              phx-target={@myself}
              class="bg-destructive hover:bg-destructive/90"
              data-confirm={
                gettext("Are you sure you want to delete this user? This action cannot be undone.")
              }
            >
              {gettext("Delete User")}
            </.button>
          </div>
          <.button phx-disable-with={gettext("Saving...")}>
            {gettext("Save User")}
          </.button>
        </div>
      </.simple_form>

      <div :if={@can_manage?} class="mt-4 flex flex-col gap-2">
        <p class="text-sm leading-none font-medium">{gettext("Admin Tools")}</p>

        <.form
          :if={@user.id}
          for={%{}}
          id="assume-user-form"
          action={~p"/users/hijack"}
          method="post"
        >
          <.input name="user_id" value={@user.id} type="hidden" />
          <.button phx-disable-with={gettext("Confirming...")}>
            {gettext("Assume User Identity")}
          </.button>
          <p class="mt-2 text-xs text-muted-foreground">
            {gettext("This will log you in as this user for debugging purposes.")}
          </p>
        </.form>
      </div>
    </div>
    """
  end

  @impl true
  def update(%{user: user} = assigns, socket) do
    # Always preload memberships for existing users
    user =
      if user.id do
        Tiki.Repo.preload(user, memberships: :team)
      else
        user
      end

    form = to_form(user_changeset(user))

    {:ok,
     socket
     |> assign(assigns)
     |> assign(:can_manage?, Tiki.Policy.authorize?(:user_manage, assigns.current_user))
     |> assign(:form, form)
     |> assign(:user, user)}
  end

  @impl true
  def handle_event("validate", %{"user" => user_params}, socket) do
    form =
      socket.assigns.user
      |> user_changeset(user_params)
      |> to_form()

    {:noreply, assign(socket, form: form)}
  end

  def handle_event("save", %{"user" => user_params}, socket) do
    if Tiki.Policy.authorize?(:user_manage, socket.assigns.current_user) do
      save_user(socket, socket.assigns.action, user_params)
    else
      {:noreply, unauthorized(socket)}
    end
  end

  def handle_event("delete_user", _, socket) do
    case Accounts.delete_user(scope(socket), socket.assigns.user) do
      {:ok, _user} ->
        {:noreply,
         socket
         |> put_flash(:info, gettext("User deleted successfully"))
         |> push_patch(to: socket.assigns.patch)}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply,
         socket
         |> put_flash(:error, gettext("Error deleting user"))
         |> assign(form: to_form(changeset))}

      {:error, :unauthorized} ->
        {:noreply, unauthorized(socket)}
    end
  end

  defp save_user(socket, :new, user_params) do
    case Accounts.register_user(user_params) do
      {:ok, user} ->
        # Automatically confirm the user if confirmed_at is provided
        user =
          if Map.get(user_params, "confirmed_at") do
            {:ok, confirmed_user} =
              Accounts.admin_update_user(scope(socket), user, %{
                "confirmed_at" => Map.get(user_params, "confirmed_at")
              })

            confirmed_user
          else
            user
          end

        notify_parent({:saved, user})

        {:noreply,
         socket
         |> put_flash(:info, gettext("User created successfully"))
         |> push_patch(to: socket.assigns.patch)}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign(socket, form: to_form(changeset))}
    end
  end

  defp save_user(socket, :edit, user_params) do
    case Accounts.admin_update_user(scope(socket), socket.assigns.user, user_params) do
      {:ok, user} ->
        # Reload the user with associations
        user = Tiki.Repo.preload(user, memberships: :team)
        notify_parent({:saved, user})

        {:noreply,
         socket
         |> put_flash(:info, gettext("User updated successfully"))
         |> push_patch(to: socket.assigns.patch)}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign(socket, :form, to_form(changeset))}
    end
  end

  defp notify_parent(msg), do: send(self(), {__MODULE__, msg})

  defp scope(socket), do: Tiki.Accounts.Scope.for_user(socket.assigns.current_user)

  defp unauthorized(socket),
    do: put_flash(socket, :error, gettext("You are not authorized to do that."))

  defp user_changeset(user, attrs \\ %{}) do
    changeset =
      case user.id do
        nil ->
          Accounts.change_user_email(user, attrs)

        _ ->
          # For existing users - use a more permissive changeset for admins
          user
          |> Ecto.Changeset.cast(attrs, [
            :email,
            :first_name,
            :last_name,
            :kth_id,
            :year_tag,
            :confirmed_at,
            :locale
          ])
          |> Ecto.Changeset.validate_required([:email])
      end

    # Ensure we properly load the memberships
    user = if user.id, do: Tiki.Repo.preload(user, memberships: :team), else: user

    %{changeset | data: user}
  end

  defp title(:new, _can_manage?), do: gettext("New User")
  defp title(:edit, true), do: gettext("Edit User")
  defp title(:edit, false), do: gettext("User")
end
