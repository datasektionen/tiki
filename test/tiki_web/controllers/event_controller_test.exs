defmodule TikiWeb.EventControllerTest do
  use TikiWeb.ConnCase

  import Tiki.FormsFixtures

  alias TikiWeb.FormsLiveHelpers

  setup :register_and_log_in_user

  setup do
    response = response_fixture(%{form: %{questions: [%{name: "Q", name_sv: "F", type: "text"}]}})
    event = Tiki.Events.get_event!(Tiki.Forms.get_form!(response.form_id).event_id)
    %{event: event}
  end

  test "a manager of the event downloads a zip", %{conn: conn, user: user, event: event} do
    conn = FormsLiveHelpers.as_team_admin(conn, user, event)
    conn = get(conn, ~p"/admin/events/#{event}/attendees/form-answers/export")

    assert response(conn, 200)
    assert ["application/zip" <> _] = get_resp_header(conn, "content-type")

    assert [~s(attachment; filename=") <> rest] = get_resp_header(conn, "content-disposition")
    assert rest =~ ~r/^tiki-event-[^\s:"]+\.zip"$/
    assert {:ok, [_ | _]} = :zip.list_dir(conn.resp_body)
  end

  test "a manager of another event gets 403", %{conn: conn, user: user, event: event} do
    other = Tiki.EventsFixtures.event_fixture()
    conn = FormsLiveHelpers.as_team_admin(conn, user, other)

    conn = get(conn, ~p"/admin/events/#{event}/attendees/form-answers/export")

    assert response(conn, 403)
  end

  test "the event spec schema is public", %{event: _event} do
    conn = build_conn() |> get(~p"/api/schemas/event-spec.json")

    assert %{"title" => "Tiki event spec", "$defs" => %{"ticket_type" => _}} =
             json_response(conn, 200)
  end

  describe "export_spec" do
    test "a manager downloads the event spec as json", %{conn: conn, user: user, event: event} do
      conn = FormsLiveHelpers.as_team_admin(conn, user, event)
      conn = get(conn, ~p"/admin/events/#{event}/spec/export")

      assert ["application/json" <> _] = get_resp_header(conn, "content-type")

      assert [~s(attachment; filename=") <> rest] = get_resp_header(conn, "content-disposition")
      assert rest =~ ~r/^[a-z0-9-]+\.tiki\.json"$/

      assert %{"version" => 1, "event" => %{"name" => name}} = json_response(conn, 200)
      assert name == event.name
    end

    test "a manager of another event gets 403", %{conn: conn, user: user, event: event} do
      other = Tiki.EventsFixtures.event_fixture()
      conn = FormsLiveHelpers.as_team_admin(conn, user, other)

      conn = get(conn, ~p"/admin/events/#{event}/spec/export")

      assert response(conn, 403)
    end
  end
end
