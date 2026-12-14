defmodule TikiWeb.AdminLive.PromoCodesTest do
  use TikiWeb.ConnCase

  import Phoenix.LiveViewTest
  import Tiki.PromoCodesFixtures
  import Tiki.TicketsFixtures

  alias Tiki.PromoCodes
  alias TikiWeb.FormsLiveHelpers

  setup :register_and_log_in_user

  setup %{conn: conn, user: user} do
    batch = ticket_batch_fixture(%{max_size: 10})
    tt1 = ticket_type_fixture(%{ticket_batch_id: batch.id, restricted: true})
    tt2 = ticket_type_fixture(%{ticket_batch_id: batch.id, restricted: true})
    event = Tiki.Events.get_event!(batch.event_id)

    %{event: event, tt1: tt1, tt2: tt2, conn: FormsLiveHelpers.as_team_admin(conn, user, event)}
  end

  test "creates a promo code linked to several ticket types", ctx do
    {:ok, view, _html} = live(ctx.conn, ~p"/admin/events/#{ctx.event}/promo-codes/new")

    view
    |> form("#promo-code-form", %{
      "promo_code" => %{
        "code" => "Group1",
        "name" => "Group 1",
        "ticket_type_ids" => [ctx.tt1.id, ctx.tt2.id]
      }
    })
    |> render_submit()

    assert [pc] = PromoCodes.list_promo_codes(ctx.event.id)
    assert pc.code == "Group1"
    assert length(pc.ticket_types) == 2
    assert has_element?(view, "#promo_codes-#{pc.id}")
  end

  test "shows an error for a duplicate code", ctx do
    promo_code_fixture(ctx.event.id, [], %{"code" => "TAKEN"})
    {:ok, view, _html} = live(ctx.conn, ~p"/admin/events/#{ctx.event}/promo-codes/new")

    html =
      view
      |> form("#promo-code-form", %{"promo_code" => %{"code" => "taken"}})
      |> render_submit()

    assert html =~ "already exists for this event"
    assert length(PromoCodes.list_promo_codes(ctx.event.id)) == 1
  end

  test "edits links and deletes a code", ctx do
    pc = promo_code_fixture(ctx.event.id, [ctx.tt1])

    {:ok, view, _html} =
      live(ctx.conn, ~p"/admin/events/#{ctx.event}/promo-codes/#{pc}/edit")

    assert has_element?(view, "#promo-code-tt-#{ctx.tt1.id}[checked]")
    assert has_element?(view, "#promo_codes-#{pc.id}")

    view
    |> form("#promo-code-form", %{"promo_code" => %{"ticket_type_ids" => [ctx.tt2.id]}})
    |> render_submit()

    assert [%{ticket_types: [%{id: id}]}] = PromoCodes.list_promo_codes(ctx.event.id)
    assert id == ctx.tt2.id

    view |> element("#delete-promo-code-#{pc.id}") |> render_click()
    assert PromoCodes.list_promo_codes(ctx.event.id) == []
    refute has_element?(view, "#promo_codes-#{pc.id}")
  end
end
