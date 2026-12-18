defmodule TikiWeb.AdminLive.EventShowTest do
  use TikiWeb.ConnCase

  import Phoenix.LiveViewTest

  alias TikiWeb.FormsLiveHelpers

  setup :register_and_log_in_user

  test "copying the spec replies with the spec the download has", %{conn: conn, user: user} do
    event = Tiki.EventsFixtures.event_fixture()
    conn = FormsLiveHelpers.as_team_admin(conn, user, event)

    {:ok, view, _html} = live(conn, ~p"/admin/events/#{event}")
    view |> element("#copy-event-spec") |> render_hook("copy_spec", %{})

    assert_reply(view, %{text: text})

    {:ok, spec} =
      Tiki.EventSpecs.export(
        Tiki.FormsFixtures.manager_scope(event),
        Tiki.Events.get_event!(event.id)
      )

    assert Jason.decode!(text) == Jason.decode!(Tiki.EventSpecs.to_json(spec))
  end
end
