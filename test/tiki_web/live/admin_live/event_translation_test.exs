defmodule TikiWeb.AdminLive.EventTranslationTest do
  @moduledoc "Generate translation inside a LiveComponent (the event form)."
  use TikiWeb.ConnCase

  import Phoenix.LiveViewTest

  alias Tiki.Support.TranslationsMock
  alias TikiWeb.FormsLiveHelpers

  setup :register_and_log_in_user

  setup %{conn: conn, user: user} do
    event = Tiki.EventsFixtures.event_fixture()
    %{event: event, conn: FormsLiveHelpers.as_team_admin(conn, user, event)}
  end

  defp sv_name(view) do
    view
    |> render()
    |> LazyHTML.from_fragment()
    |> LazyHTML.query(~s|input[name="event[name_sv]"]|)
    |> LazyHTML.attribute("value")
    |> List.first()
  end

  test "translates the event name", %{conn: conn, event: event} do
    {:ok, view, _html} = live(conn, ~p"/admin/events/#{event}/edit")

    view |> element("#translate-event_name_sv") |> render_click()
    render_async(view)

    assert sv_name(view) == "sv: #{event.name}"
  end

  test "drops the result when the name changed meanwhile", %{conn: conn, event: event} do
    TranslationsMock.manual()
    {:ok, view, _html} = live(conn, ~p"/admin/events/#{event}/edit")
    original = sv_name(view)

    view |> element("#translate-event_name_sv") |> render_click()
    assert_receive {:translation_requested, task, _}
    assert has_element?(view, "#translate-event_name_sv[disabled]")

    view |> form("#event-form", event: %{name: "Something else"}) |> render_change()
    TranslationsMock.reply(task, {:ok, "Ny text"})
    render_async(view)

    assert sv_name(view) == original
    refute has_element?(view, "#translate-event_name_sv[disabled]")
  end

  test "shows the error next to the field", %{conn: conn, event: event} do
    TranslationsMock.manual()
    {:ok, view, _html} = live(conn, ~p"/admin/events/#{event}/edit")

    view |> element("#translate-event_name_sv") |> render_click()
    assert_receive {:translation_requested, task, _}
    TranslationsMock.reply(task, {:error, "rate limited"})
    render_async(view)

    assert render(view) =~ "rate limited"
  end
end
