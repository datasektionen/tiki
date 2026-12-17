defmodule TikiWeb.AdminLive.EventEditTest do
  use TikiWeb.ConnCase

  import Phoenix.LiveViewTest

  setup :register_and_log_in_user

  test "saving an event keeps its team, whichever team is selected",
       %{conn: conn, user: user} do
    event = Tiki.EventsFixtures.event_fixture()
    other_team = Tiki.TeamsFixtures.team_fixture()

    Tiki.Repo.insert!(%Tiki.Teams.Membership{
      user_id: user.id,
      team_id: event.team_id,
      role: :member
    })

    Tiki.Repo.insert!(%Tiki.Teams.Membership{
      user_id: user.id,
      team_id: other_team.id,
      role: :admin
    })

    conn = Plug.Test.init_test_session(conn, %{current_team_id: other_team.id})

    {:ok, view, _html} = live(conn, ~p"/admin/events/#{event}/edit")
    view |> form("#event-form", event: %{name: "Renamed"}) |> render_submit()

    saved = Tiki.Events.get_event!(event.id)
    assert saved.name == "Renamed"
    assert saved.team_id == event.team_id
  end
end
