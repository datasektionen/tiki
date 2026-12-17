defmodule TikiWeb.AdminLive.EventTeamTest do
  @moduledoc """
  Event admin pages select the event's team, if the user may read it.
  """
  use TikiWeb.ConnCase

  import Phoenix.LiveViewTest
  import Tiki.EventsFixtures

  setup :register_and_log_in_user

  setup %{user: user} do
    own = Tiki.TeamsFixtures.team_fixture()
    other = Tiki.TeamsFixtures.team_fixture()
    Tiki.Repo.insert!(%Tiki.Teams.Membership{user_id: user.id, team_id: own.id, role: :member})

    %{
      own: own,
      own_event: event_fixture(%{team_id: own.id}),
      other_event: event_fixture(%{team_id: other.id})
    }
  end

  defp select_team(conn, team_id),
    do: Plug.Test.init_test_session(conn, %{current_team_id: team_id})

  defp join(user, event, role \\ :member) do
    Tiki.Repo.insert!(%Tiki.Teams.Membership{
      user_id: user.id,
      team_id: event.team_id,
      role: role
    })
  end

  test "selects the event's team when the user is in it", ctx do
    join(ctx.user, ctx.other_event)

    conn = ctx.conn |> select_team(ctx.own.id) |> get(~p"/admin/events/#{ctx.other_event}")

    assert get_session(conn, :current_team_id) == ctx.other_event.team_id
    assert {:ok, view, _html} = live(conn)
    assert view.module == TikiWeb.AdminLive.Event.Show
  end

  test "selects the event's team when no team is selected", ctx do
    conn = get(ctx.conn, ~p"/admin/events/#{ctx.own_event}/attendees")

    assert get_session(conn, :current_team_id) == ctx.own_event.team_id
  end

  test "auditors and site admins switch to any team", ctx do
    for permission <- ["audit", "admin"] do
      user =
        Tiki.AccountsFixtures.user_fixture() |> Tiki.AccountsFixtures.grant_permission(permission)

      conn =
        build_conn()
        |> log_in_user(user)
        |> select_team(ctx.own.id)
        |> get(~p"/admin/events/#{ctx.other_event}")

      assert get_session(conn, :current_team_id) == ctx.other_event.team_id
    end
  end

  test "keeps the selection when the user may not read the event's team", ctx do
    conn = ctx.conn |> select_team(ctx.own.id) |> get(~p"/admin/events/#{ctx.other_event}")

    assert get_session(conn, :current_team_id) == ctx.own.id
    assert redirected_to(conn) == ~p"/admin"
  end

  test "live navigation to another team's event reloads the page with that team", ctx do
    join(ctx.user, ctx.other_event)
    conn = select_team(ctx.conn, ctx.own.id)
    {:ok, view, _html} = live(conn, ~p"/admin/events/#{ctx.own_event}")

    path = ~p"/admin/events/#{ctx.other_event}/attendees?q=anna"

    assert {:error, {:redirect, %{to: ^path}}} = live_redirect(view, to: path)

    conn = get(conn, path)
    assert get_session(conn, :current_team_id) == ctx.other_event.team_id
    assert {:ok, _view, _html} = live(conn)
  end

  test "live navigation to an event of a team the user may not read doesn't switch", ctx do
    {:ok, view, _html} =
      ctx.conn |> select_team(ctx.own.id) |> live(~p"/admin/events/#{ctx.own_event}")

    assert {:error, {:redirect, %{to: "/admin"}}} =
             live_redirect(view, to: ~p"/admin/events/#{ctx.other_event}")
  end

  test "public event pages don't change the selected team", ctx do
    join(ctx.user, ctx.other_event)

    conn = ctx.conn |> select_team(ctx.own.id) |> get(~p"/events/#{ctx.other_event}")

    assert get_session(conn, :current_team_id) == ctx.own.id
  end
end
