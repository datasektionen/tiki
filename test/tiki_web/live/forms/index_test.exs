defmodule TikiWeb.Forms.IndexTest do
  use TikiWeb.ConnCase

  import Phoenix.LiveViewTest
  import Tiki.FormsFixtures

  alias TikiWeb.FormsLiveHelpers

  setup :register_and_log_in_user

  setup do
    form = form_fixture(%{name: "Dietary needs"})
    %{form: form, event: Tiki.Events.get_event!(form.event_id)}
  end

  test "lists the forms of the event with links to create and edit", ctx do
    conn = FormsLiveHelpers.as_team_admin(ctx.conn, ctx.user, ctx.event)
    {:ok, view, _html} = live(conn, ~p"/admin/events/#{ctx.event}/forms")

    assert has_element?(view, "#forms")
    assert has_element?(view, "#forms-#{ctx.form.id}", "Dietary needs")
    assert has_element?(view, ~s|a[href="/admin/events/#{ctx.event.id}/forms/new"]|)

    assert has_element?(
             view,
             ~s|a[href="/admin/events/#{ctx.event.id}/forms/#{ctx.form.id}/edit"]|
           )
  end

  test "deleting a form removes it from the list", ctx do
    conn = FormsLiveHelpers.as_team_admin(ctx.conn, ctx.user, ctx.event)
    {:ok, view, _html} = live(conn, ~p"/admin/events/#{ctx.event}/forms")

    view
    |> element("#forms-#{ctx.form.id} a[phx-click*=delete]")
    |> render_click()

    refute has_element?(view, "#forms-#{ctx.form.id}")
    assert_raise Ecto.NoResultsError, fn -> Tiki.Forms.get_form!(ctx.form.id) end
  end

  test "users without access are redirected", ctx do
    conn = Plug.Test.init_test_session(ctx.conn, %{current_team_id: ctx.event.team_id})

    assert {:error, {:redirect, %{to: "/", flash: %{"error" => _}}}} =
             live(conn, ~p"/admin/events/#{ctx.event}/forms")
  end
end
