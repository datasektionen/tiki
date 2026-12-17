defmodule TikiWeb.UserAuth do
  use TikiWeb, :verified_routes

  import Plug.Conn
  import Phoenix.Controller

  alias Tiki.Accounts
  alias Tiki.Teams
  use Gettext, backend: TikiWeb.Gettext

  @supported_langs Gettext.known_locales(TikiWeb.Gettext)

  # Make the remember me cookie valid for 60 days.
  # If you want bump or reduce this value, also change
  # the token expiry itself in UserToken.
  @max_age 60 * 60 * 24 * 60
  @remember_me_cookie "_tiki_web_user_remember_me"
  @remember_me_options [sign: true, max_age: @max_age, same_site: "Lax"]

  @doc """
  Logs the user in.

  It renews the session ID and clears the whole session
  to avoid fixation attacks. See the renew_session
  function to customize this behaviour.

  It also sets a `:live_socket_id` key in the session,
  so LiveView sessions are identified and automatically
  disconnected on log out. The line can be safely removed
  if you are not using LiveView.
  """
  def log_in_user(conn, user, params \\ %{}) do
    # Ask Hive again for this user's permissions and team roles.
    Teams.refresh_hive(user)
    token = Accounts.generate_user_session_token(user)
    user_return_to = get_session(conn, :user_return_to)

    conn
    |> renew_session()
    |> put_token_in_session(token)
    |> put_user_picture_in_session(user)
    |> maybe_write_remember_me_cookie(token, params)
    |> redirect(to: user_return_to || signed_in_path(conn))
  end

  defp maybe_write_remember_me_cookie(conn, token, %{"remember_me" => "true"}) do
    put_resp_cookie(conn, @remember_me_cookie, token, @remember_me_options)
  end

  defp maybe_write_remember_me_cookie(conn, _token, _params) do
    conn
  end

  # This function renews the session ID and erases the whole
  # session to avoid fixation attacks. If there is any data
  # in the session you may want to preserve after log in/log out,
  # you must explicitly fetch the session data before clearing
  # and then immediately set it after clearing, for example:
  #
  #     defp renew_session(conn) do
  #       preferred_locale = get_session(conn, :preferred_locale)
  #
  #       conn
  #       |> configure_session(renew: true)
  #       |> clear_session()
  #       |> put_session(:preferred_locale, preferred_locale)
  #     end
  #
  defp renew_session(conn) do
    conn
    |> configure_session(renew: true)
    |> clear_session()
  end

  @doc """
  Logs the user out.

  It clears all session data for safety. See renew_session.
  """
  def log_out_user(conn) do
    user_token = get_session(conn, :user_token)
    user_token && Accounts.delete_user_session_token(user_token)

    if live_socket_id = get_session(conn, :live_socket_id) do
      TikiWeb.Endpoint.broadcast(live_socket_id, "disconnect", %{})
    end

    conn
    |> renew_session()
    |> delete_resp_cookie(@remember_me_cookie)
    |> redirect(to: ~p"/")
  end

  @doc """
  Authenticates the user by looking into the session
  and remember me token.
  """
  def fetch_current_user(conn, _opts) do
    {user_token, conn} = ensure_user_token(conn)

    user =
      user_token &&
        Accounts.get_user_by_session_token(user_token)
        |> assign_user_picture_from_session(get_session(conn))

    team =
      case get_session(conn, :current_team_id) do
        nil -> nil
        team_id -> Teams.get_team(team_id)
      end

    scope =
      Accounts.Scope.for_user(user)
      |> Accounts.Scope.put_team(team)

    assign(conn, :current_user, user)
    |> assign(:current_team, team)
    |> assign(:current_scope, scope)
  end

  @doc """
  Puts the event from the `event_id` param in the scope.

  On admin pages it also selects the event's team when another team (or none)
  is selected, so an event page never shows another team as the current one.
  Only switches to a team the user may read (`:team_read`).
  """
  def assign_event_to_scope(conn, _opts) do
    if event_id = conn.params["event_id"] do
      event = Tiki.Events.get_event!(event_id)
      conn = maybe_select_event_team(conn, event)
      assign(conn, :current_scope, Accounts.Scope.put_event(conn.assigns.current_scope, event))
    else
      conn
    end
  end

  defp maybe_select_event_team(%{path_info: ["admin" | _]} = conn, event) do
    %{current_user: user, current_team: current_team} = conn.assigns

    case event_team_to_select(user, current_team, event) do
      nil ->
        conn

      new_team ->
        conn
        |> put_session(:current_team_id, new_team.id)
        |> assign(:current_team, new_team)
        |> assign(:current_scope, Accounts.Scope.put_team(conn.assigns.current_scope, new_team))
    end
  end

  defp maybe_select_event_team(conn, _event), do: conn

  # The event's team, if it isn't selected and the user may select it.
  defp event_team_to_select(user, current_team, event) do
    with %Accounts.User{} <- user,
         false <- match?(%Teams.Team{id: id} when id == event.team_id, current_team),
         new_team = Teams.get_team!(event.team_id),
         :ok <- Tiki.Policy.authorize(:team_read, user, new_team) do
      new_team
    else
      _ -> nil
    end
  end

  @doc """
  Fetches the locale from the session and assigns it to the socket.
  """
  def fetch_locale(conn, _opts) do
    locale =
      case conn.assigns.current_user do
        nil -> locale_from_header(conn)
        user -> user.locale
      end

    conn = put_session(conn, :locale, locale)
    Gettext.put_locale(TikiWeb.Gettext, locale)
    Cldr.put_locale(Tiki.Cldr, Tiki.Cldr.wrap_locale(locale))
    conn
  end

  defp locale_from_header(conn) do
    parse_locale = fn entry ->
      case String.split(entry, ";q=", trim: true) do
        [lang, q | _] -> {lang, parse_q(q)}
        [lang] -> {lang, 1.0}
        _ -> {"en", 1.0}
      end
    end

    with [locale | _] <- get_req_header(conn, "accept-language"),
         languages <- String.split(locale, ",", trim: true) do
      Enum.map(languages, parse_locale)
      |> Enum.sort_by(fn {_, q} -> -q end)
      |> Enum.map(fn {lang, _} -> lang end)
      |> Enum.find("en", fn lang -> lang in @supported_langs end)
    else
      _ -> "en"
    end
  end

  defp parse_q(q) do
    case Float.parse(q) do
      {float, _} -> float
      :error -> 1.0
    end
  end

  defp ensure_user_token(conn) do
    if token = get_session(conn, :user_token) do
      {token, conn}
    else
      conn = fetch_cookies(conn, signed: [@remember_me_cookie])

      if token = conn.cookies[@remember_me_cookie] do
        {token, put_token_in_session(conn, token)}
      else
        {nil, conn}
      end
    end
  end

  @doc """
  Handles mounting and authenticating the current_user in LiveViews.

  ## `on_mount` arguments

    * `:mount_current_user` - Assigns current_user
      to socket assigns based on user_token, or nil if
      there's no user_token or no matching user.

    * `:ensure_authenticated` - Authenticates the user from the session,
      and assigns the current_user to socket assigns based
      on user_token.
      Redirects to login page if there's no logged user.

    * `:redirect_if_user_is_authenticated` - Authenticates the user from the session.
      Redirects to signed_in_path if there's a logged user.

    * `{:authorize, action}` - Authorizes the current user for the given action via let_me.

  ## Examples

  Use the `on_mount` lifecycle macro in LiveViews to mount or authenticate
  the current_user:

      defmodule TikiWeb.PageLive do
        use TikiWeb, :live_view

        on_mount {TikiWeb.UserAuth, :mount_current_user}
        ...
      end

  Or use the `live_session` of your router to invoke the on_mount callback:

      live_session :authenticated, on_mount: [{TikiWeb.UserAuth, :ensure_authenticated}] do
        live "/profile", ProfileLive, :index
      end
  """
  def on_mount(:mount_current_user, _params, session, socket) do
    {:cont, mount_current_user(session, socket)}
  end

  def on_mount(:ensure_authenticated, _params, session, socket) do
    socket = mount_current_user(session, socket)

    if socket.assigns.current_user do
      {:cont, socket}
    else
      socket =
        socket
        |> Phoenix.LiveView.put_flash(:error, gettext("You must log in to access this page."))
        |> Phoenix.LiveView.redirect(to: ~p"/users/log_in")

      {:halt, socket}
    end
  end

  def on_mount({:authorize, action}, _params, _session, socket) do
    with %Accounts.User{} = user <- socket.assigns.current_user,
         :ok <- Tiki.Policy.authorize(action, user) do
      {:cont, socket}
    else
      _ ->
        {:halt,
         socket
         |> Phoenix.LiveView.put_flash(:error, gettext("You are not authorized to do that."))
         |> Phoenix.LiveView.redirect(to: ~p"/")}
    end
  end

  def on_mount(:load_team_roles, _params, _session, socket) do
    user = Teams.load_roles(socket.assigns.current_user)

    {:cont,
     Phoenix.Component.assign(socket,
       current_user: user,
       current_scope: %{socket.assigns.current_scope | user: user}
     )}
  end

  def on_mount(:ensure_team, _params, session, socket) do
    socket = mount_current_user(session, socket)

    if socket.assigns.current_team do
      {:cont, socket}
    else
      socket =
        socket
        |> Phoenix.LiveView.put_flash(
          :error,
          gettext("You must select a team to access this page.")
        )
        |> Phoenix.LiveView.redirect(to: ~p"/admin/select-team")

      {:halt, socket}
    end
  end

  def on_mount(:assign_event_to_scope, %{"event_id" => event_id}, _session, socket) do
    case socket.assigns.current_scope do
      %{event: nil} = scope ->
        event = Tiki.Events.get_event!(event_id)

        socket =
          Phoenix.Component.assign(socket, :current_scope, Accounts.Scope.put_event(scope, event))

        case event_team_to_select(socket.assigns.current_user, socket.assigns.current_team, event) do
          nil -> {:cont, socket}
          new_team -> {:cont, select_event_team(socket, new_team)}
        end

      _ ->
        {:cont, socket}
    end
  end

  # No event id
  def on_mount(:assign_event_to_scope, _, _session, socket), do: {:cont, socket}

  def on_mount(:redirect_if_user_is_authenticated, _params, session, socket) do
    socket = mount_current_user(session, socket)

    if socket.assigns.current_user do
      {:halt, Phoenix.LiveView.redirect(socket, to: signed_in_path(socket))}
    else
      {:cont, socket}
    end
  end

  # A LiveView can't write the session cookie,
  # reload the page over HTTP so the plug saves the team.
  defp select_event_team(socket, team) do
    socket
    |> Phoenix.Component.assign(:current_team, team)
    |> Phoenix.Component.assign(
      :current_scope,
      Accounts.Scope.put_team(socket.assigns.current_scope, team)
    )
    |> reload()
  end

  @doc """
  Reloads a LiveView over HTTP at its current URL (path and query), once its
  params are known. Call it from `on_mount`, e.g. when the session must
  change: only an HTTP request can write it.
  """
  def reload(socket) do
    Phoenix.LiveView.attach_hook(socket, :reload, :handle_params, fn _params, uri, socket ->
      %URI{path: path, query: query} = URI.parse(uri)
      to = if query, do: "#{path}?#{query}", else: path
      {:halt, Phoenix.LiveView.redirect(socket, to: to)}
    end)
  end

  defp mount_current_user(session, socket) do
    Phoenix.Component.assign_new(socket, :locale, fn ->
      locale = session["locale"] || "en"
      Gettext.put_locale(TikiWeb.Gettext, locale)
      Cldr.put_locale(Tiki.Cldr, Tiki.Cldr.wrap_locale(locale))
      locale
    end)
    |> Phoenix.Component.assign_new(:current_user, fn ->
      if user_token = session["user_token"] do
        Accounts.get_user_by_session_token(user_token)
        |> assign_user_picture_from_session(session)
      end
    end)
    |> Phoenix.Component.assign_new(:current_team, fn ->
      with team_id when not is_nil(team_id) <- session["current_team_id"],
           %Tiki.Teams.Team{} = team <- Teams.get_team(team_id) do
        team
      end
    end)
    |> Phoenix.Component.assign_new(:current_scope, fn %{current_user: user, current_team: team} ->
      Accounts.Scope.for_user(user) |> Accounts.Scope.put_team(team)
    end)
    |> Phoenix.Component.assign_new(:current_path, fn ->
      session["current_path"]
    end)
  end

  @doc """
  Used for routes that require the user to not be authenticated.
  """
  def redirect_if_user_is_authenticated(conn, _opts) do
    if conn.assigns[:current_user] do
      conn
      |> redirect(to: signed_in_path(conn))
      |> halt()
    else
      conn
    end
  end

  @doc """
  Used for routes that require the user to be authenticated.

  If you want to enforce the user email is confirmed before
  they use the application at all, here would be a good place.
  """
  def require_authenticated_user(conn, _opts) do
    if conn.assigns[:current_user] do
      conn
    else
      conn
      |> put_flash(:error, gettext("You must log in to access this page."))
      |> maybe_store_return_to()
      |> redirect(to: ~p"/users/log_in?return_to=#{current_path(conn)}")
      |> halt()
    end
  end

  def require_manager(conn, opts) do
    conn = require_authenticated_user(conn, opts)
    user = conn.assigns.current_user && Teams.load_roles(conn.assigns.current_user)

    if Tiki.Policy.authorize?(:tiki_manage, user) do
      conn
      |> assign(:current_user, user)
      |> assign(:current_scope, %{conn.assigns.current_scope | user: user})
    else
      conn
      |> put_flash(:error, gettext("You need to be an admin to access this page."))
      |> maybe_store_return_to()
      |> redirect(to: ~p"/users/log_in?return_to=#{current_path(conn)}")
      |> halt()
    end
  end

  def require_flags_permission(conn, opts) do
    conn = require_authenticated_user(conn, opts)

    with :ok <- Tiki.Policy.authorize(:flags_admin, conn.assigns.current_user) do
      conn
    else
      _ ->
        conn
        |> put_flash(:error, gettext("You need to be an admin to access this page."))
        |> maybe_store_return_to()
        |> redirect(to: ~p"/users/log_in?return_to=#{current_path(conn)}")
        |> halt()
    end
  end

  def fetch_current_path(conn, _opts) do
    conn
    |> put_session(:current_path, current_path(conn))
    |> assign(:current_path, current_path(conn))
  end

  defp put_token_in_session(conn, token) do
    conn
    |> put_session(:user_token, token)
    |> put_session(:live_socket_id, "users_sessions:#{Base.url_encode64(token)}")
  end

  defp put_user_picture_in_session(conn, user) do
    put_session(conn, :picture_url, user.picture_url)
  end

  defp assign_user_picture_from_session(%Accounts.User{} = user, session) do
    picture_url = session["picture_url"]

    case picture_url do
      nil -> user
      picture -> Map.put(user, :picture_url, picture)
    end
  end

  defp assign_user_picture_from_session(user, _session), do: user

  defp maybe_store_return_to(%{method: "GET"} = conn) do
    put_session(conn, :user_return_to, current_path(conn))
  end

  defp maybe_store_return_to(conn), do: conn

  defp signed_in_path(_conn), do: ~p"/"
end
