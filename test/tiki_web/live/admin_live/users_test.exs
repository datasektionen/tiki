defmodule TikiWeb.AdminLive.UsersTest do
  use TikiWeb.ConnCase

  import Phoenix.LiveViewTest
  import Tiki.AccountsFixtures

  setup :register_and_log_in_user

  setup %{conn: conn, user: user} do
    grant_permission(user, "admin")
    team = Tiki.TeamsFixtures.team_fixture()

    %{conn: Plug.Test.init_test_session(conn, %{current_team_id: team.id})}
  end

  test "pages through users; page links patch the URL", %{conn: conn, user: user} do
    # 50 per page: the logged in admin plus 50 more makes two pages
    for _ <- 1..50, do: unconfirmed_user_fixture()

    {:ok, view, _html} = live(conn, ~p"/admin/users")
    refute has_element?(view, "#users-#{user.id}")
    assert has_element?(view, "#users-pagination [aria-current=page][data-page='1']")

    # the next link
    view
    |> element("#users-pagination a[aria-label][data-page='2']")
    |> render_click()

    assert_patch(view, ~p"/admin/users?page=2")
    assert has_element?(view, "#users-#{user.id}")
    assert has_element?(view, "#users-pagination [aria-current=page][data-page='2']")
  end

  test "searching filters the list", %{conn: conn} do
    anna =
      user_fixture()
      |> Ecto.Changeset.change(first_name: "Anna", last_name: "Svensson")
      |> Tiki.Repo.update!()

    other = user_fixture()

    {:ok, view, _html} = live(conn, ~p"/admin/users")

    view
    |> form("#search-form", %{q: "Anna Svensson"})
    |> render_change()

    assert has_element?(view, "#users-#{anna.id}")
    refute has_element?(view, "#users-#{other.id}")
  end

  test "the edit sheet keeps the search, also after saving", %{conn: conn, user: user} do
    other = user_fixture(%{email: "kalle.karlsson@kth.se"})
    {:ok, view, _html} = live(conn, ~p"/admin/users?q=#{user.email}")

    view |> element("#users-#{user.id} a[href*='/edit']") |> render_click()

    assert_patch(view, ~p"/admin/users/#{user.id}/edit?q=#{user.email}")
    assert has_element?(view, "#user-form-sheet")
    assert has_element?(view, "#users-#{user.id}")
    refute has_element?(view, "#users-#{other.id}")

    view |> form("#user-form", %{user: %{first_name: "Renamed"}}) |> render_submit()

    assert_patch(view, ~p"/admin/users?q=#{user.email}")
    refute has_element?(view, "#user-form-sheet")
    assert Tiki.Accounts.get_user!(user.id).first_name == "Renamed"
  end

  describe "auditors" do
    setup %{conn: conn} do
      auditor = user_fixture() |> grant_permission("audit")
      %{conn: log_in_user(conn, auditor)}
    end

    test "see users but not the edit actions", %{conn: conn} do
      other = user_fixture()

      {:ok, view, _html} = live(conn, ~p"/admin/users/#{other.id}/edit")

      assert has_element?(view, "#users-#{other.id}")
      refute has_element?(view, "[phx-click=delete_user]")
      refute has_element?(view, "#assume-user-form")
    end
  end

  test "opens without a selected team", %{conn: conn, user: user} do
    conn = Plug.Test.init_test_session(conn, %{current_team_id: nil})

    {:ok, view, _html} = live(conn, ~p"/admin/users")
    assert has_element?(view, "#users-#{user.id}")
  end
end
