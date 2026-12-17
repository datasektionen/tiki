defmodule TikiWeb.UserSessionControllerTest do
  use TikiWeb.ConnCase, async: true

  import Tiki.AccountsFixtures

  setup do
    %{
      user: user_fixture(first_name: "John", last_name: "Doe"),
      unconfirmed_user: unconfirmed_user_fixture()
    }
  end

  describe "POST /users/log_in" do
    test "logs the user in", %{conn: conn, user: user} do
      {token, _hashed_token} = generate_user_magic_link_token(user)

      conn =
        post(conn, ~p"/users/log_in", %{
          "user" => %{"token" => token}
        })

      assert get_session(conn, :user_token)
      assert redirected_to(conn) == ~p"/"

      # Now do a logged in request and assert on the menu
      conn = get(conn, ~p"/")
      response = html_response(conn, 200)
      assert response =~ user.full_name
      assert response =~ ~p"/account/settings"
    end

    test "logs the user in with return to", %{conn: conn, user: user} do
      {token, _hashed_token} = generate_user_magic_link_token(user)

      conn =
        conn
        |> init_test_session(user_return_to: "/foo/bar")
        |> post(~p"/users/log_in", %{
          "user" => %{"token" => token}
        })

      assert redirected_to(conn) == "/foo/bar"
      assert Phoenix.Flash.get(conn.assigns.flash, :info) =~ "Welcome back!"
    end

    test "confirms unconfirmed user", %{conn: conn, unconfirmed_user: user} do
      {token, _hashed_token} = generate_user_magic_link_token(user)

      conn =
        post(conn, ~p"/users/log_in", %{
          "user" => %{"token" => token}
        })

      assert get_session(conn, :user_token)
      assert Phoenix.Flash.get(conn.assigns.flash, :info) =~ "Welcome back"
      assert redirected_to(conn) == ~p"/"

      assert Tiki.Accounts.get_user!(user.id).confirmed_at

      # Now do a logged in request and assert on the menu
      conn = get(conn, ~p"/")
      response = html_response(conn, 200)
      assert response =~ user.email
      assert response =~ ~p"/account/settings"
      assert response =~ ~p"/account/log_out"
    end

    test "redirects to login page with invalid token", %{conn: conn} do
      conn =
        post(conn, ~p"/users/log_in", %{
          "user" => %{"token" => "invalid"}
        })

      assert Phoenix.Flash.get(conn.assigns.flash, :error) =~
               "The link is invalid or it has expired"

      assert redirected_to(conn) == ~p"/users/log_in"
    end
  end

  describe "DELETE /users/log_out" do
    test "logs the user out", %{conn: conn, user: user} do
      conn = conn |> log_in_user(user) |> delete(~p"/account/log_out")
      assert redirected_to(conn) == ~p"/"
      refute get_session(conn, :user_token)
      assert Phoenix.Flash.get(conn.assigns.flash, :info) =~ "Logged out successfully"
    end

    test "succeeds even if the user is not logged in", %{conn: conn} do
      conn = delete(conn, ~p"/account/log_out")
      assert redirected_to(conn) == ~p"/"
      refute get_session(conn, :user_token)
      assert Phoenix.Flash.get(conn.assigns.flash, :info) =~ "Logged out successfully"
    end
  end

  describe "GET /admin/set_team/:team_id" do
    setup %{conn: conn, user: user} do
      team = Tiki.TeamsFixtures.team_fixture()
      Tiki.Repo.insert!(%Tiki.Teams.Membership{user_id: user.id, team_id: team.id, role: :member})

      %{conn: log_in_user(conn, user), team: team}
    end

    test "selects a team the user is in", %{conn: conn, team: team} do
      conn = get(conn, ~p"/admin/set_team/#{team.id}")
      assert get_session(conn, :current_team_id) == team.id
    end

    test "refuses a team the user isn't in", %{conn: conn} do
      other = Tiki.TeamsFixtures.team_fixture()

      conn = get(conn, ~p"/admin/set_team/#{other.id}")
      refute get_session(conn, :current_team_id)
    end

    test "site admins select any team", %{conn: conn} do
      other = Tiki.TeamsFixtures.team_fixture()
      admin = admin_user_fixture()

      conn = conn |> log_in_user(admin) |> get(~p"/admin/set_team/#{other.id}")
      assert get_session(conn, :current_team_id) == other.id
    end
  end

  describe "POST /users/hijack" do
    test "site admins log in as another user", %{conn: conn, user: user} do
      conn =
        conn
        |> log_in_user(admin_user_fixture())
        |> post(~p"/users/hijack", %{"user_id" => user.id})

      assert Tiki.Accounts.get_user_by_session_token(get_session(conn, :user_token)).id == user.id
    end

    test "auditors can't log in as another user", %{conn: conn, user: user} do
      auditor = user_fixture() |> grant_permission("audit")

      conn =
        conn
        |> log_in_user(auditor)
        |> post(~p"/users/hijack", %{"user_id" => user.id})

      refute Tiki.Accounts.get_user_by_session_token(get_session(conn, :user_token)).id ==
               user.id
    end
  end
end
