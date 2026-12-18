defmodule TikiWeb.AdminLive.AttendeesExportTest do
  use TikiWeb.ConnCase

  import Phoenix.LiveViewTest
  import Tiki.FormsFixtures

  alias TikiWeb.AdminLive.Attendees.Columns
  alias TikiWeb.FormsLiveHelpers

  setup :register_and_log_in_user

  setup %{conn: conn, user: user} do
    {order, form} = paid_order_fixture([%{name: "Food", name_sv: "Mat", type: "text"}], 2)
    [named, other] = order.tickets
    [question] = form.questions

    {:ok, _} =
      Tiki.Forms.save_response(
        Tiki.Orders.get_ticket!(named.id),
        response_params(%{question.id => "Vegan"}, %{
          "attendee_name" => "Greta Garbo",
          "attendee_email" => "g@g.se"
        })
      )

    event = Tiki.Events.get_event!(order.event_id)

    batch = Tiki.TicketsFixtures.ticket_batch_fixture(%{event: event})
    vip = Tiki.TicketsFixtures.ticket_type_fixture(%{ticket_batch_id: batch.id})
    # the questions are columns of the event's forms (the fixture's ticket types
    # are in other events)
    vip |> Ecto.Changeset.change(form_id: form.id) |> Tiki.Repo.update!()
    vip_order = Tiki.OrdersFixtures.order_fixture(%{event_id: event.id, status: :paid})

    vip_ticket =
      Tiki.OrdersFixtures.ticket_fixture(%{order_id: vip_order.id, ticket_type_id: vip.id})

    %{
      event: event,
      named: named,
      other: other,
      vip: vip,
      vip_ticket: vip_ticket,
      question: question,
      user: user,
      conn: FormsLiveHelpers.as_team_admin(conn, user, event)
    }
  end

  defp csv(conn, event, params) do
    conn = get(conn, ~p"/admin/events/#{event}/attendees/export?#{params}")
    assert ["text/csv" <> _] = get_resp_header(conn, "content-type")
    NimbleCSV.RFC4180.parse_string(response(conn, 200), skip_headers: false)
  end

  describe "csv" do
    test "has the rows and columns of the view", ctx do
      [header | rows] =
        csv(ctx.conn, ctx.event, %{"q" => "Garbo", "cols" => "email,q#{ctx.question.id}"})

      assert length(header) == 3
      assert rows == [["Greta Garbo", "g@g.se", "Vegan"]]
    end

    test "filters by ticket type, every page", ctx do
      [_header | rows] = csv(ctx.conn, ctx.event, %{"ticket_type" => ctx.vip.id, "page" => "2"})

      assert length(rows) == 1

      [_header | rows] =
        csv(ctx.conn, ctx.event, %{"answer" => %{"#{ctx.question.id}" => ["vegan"]}})

      assert [["Greta Garbo" | _]] = rows
    end

    test "a manager of another event gets 403", ctx do
      other = Tiki.EventsFixtures.event_fixture()
      %{conn: conn, user: user} = register_and_log_in_user(%{conn: build_conn()})
      conn = FormsLiveHelpers.as_team_admin(conn, user, other)

      conn = get(conn, ~p"/admin/events/#{ctx.event}/attendees/export")

      assert response(conn, 403)
    end
  end

  test "copying replies with the rows of the view as tab separated text", ctx do
    {:ok, view, _html} =
      live(ctx.conn, ~p"/admin/events/#{ctx.event}/attendees?cols=email,q#{ctx.question.id}")

    view |> element("#copy-attendees") |> render_hook("copy_rows", %{})

    assert_reply(view, %{text: text})
    [_header | rows] = text |> String.split("\n") |> Enum.map(&String.split(&1, "\t"))

    assert length(rows) == 3
    assert ["Greta Garbo", "g@g.se", "Vegan"] in rows
  end

  test "cells can't start a formula, and tsv cells stay on one line" do
    columns = [%{key: "name", label: "Name"}]
    rows = Columns.rows(columns, [%{name: "=HYPERLINK(1)"}, %{name: "a\tb\nc"}])

    assert Columns.to_tsv(rows) == "Name\n'=HYPERLINK(1)\na b c"

    assert [_, ["'=HYPERLINK(1)"], ["a\tb\nc"]] =
             rows |> Columns.to_csv() |> NimbleCSV.RFC4180.parse_string(skip_headers: false)
  end
end
