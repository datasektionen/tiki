defmodule TikiWeb.AdminLive.ImageUploadTest do
  use TikiWeb.ConnCase

  import Phoenix.LiveViewTest

  alias TikiWeb.FormsLiveHelpers

  setup :register_and_log_in_user

  setup %{conn: conn, user: user} do
    event = Tiki.EventsFixtures.event_fixture()
    event = Tiki.Repo.update!(Ecto.Changeset.change(event, image_url: "uploads/cover"))
    %{event: event, conn: FormsLiveHelpers.as_team_admin(conn, user, event)}
  end

  test "shows the current event image and can remove it", %{conn: conn, event: event} do
    {:ok, view, _html} = live(conn, ~p"/admin/events/#{event}/edit")

    assert has_element?(view, "#event_image_url-current img")

    view |> element("#event-form") |> render_change(%{event: %{image_url: ""}})
    refute has_element?(view, "#event_image_url-current")

    view |> element("#event-form") |> render_submit(%{event: %{image_url: ""}})
    assert Tiki.Events.get_event!(event.id).image_url == nil
  end

  test "keeps the current image when saving without changes", %{conn: conn, event: event} do
    {:ok, view, _html} = live(conn, ~p"/admin/events/#{event}/edit")

    view |> form("#event-form") |> render_submit()
    assert Tiki.Events.get_event!(event.id).image_url == "uploads/cover"
  end
end
