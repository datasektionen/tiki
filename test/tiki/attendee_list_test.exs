defmodule Tiki.AttendeeListTest do
  @moduledoc "Orders.list_attendees/4: the attendee and check-in lists."
  use Tiki.DataCase

  alias Tiki.Accounts.Scope
  alias Tiki.Orders

  setup do
    event = Tiki.EventsFixtures.event_fixture()
    batch = Tiki.TicketsFixtures.ticket_batch_fixture(%{event: event})
    ticket_type = Tiki.TicketsFixtures.ticket_type_fixture(%{ticket_batch_id: batch.id})
    other_type = Tiki.TicketsFixtures.ticket_type_fixture(%{ticket_batch_id: batch.id})
    form = Tiki.FormsFixtures.form_fixture()

    ticket = fn buyer, details, type ->
      user =
        Tiki.AccountsFixtures.user_fixture()
        |> Ecto.Changeset.change(buyer)
        |> Repo.update!()

      order = Tiki.OrdersFixtures.order_fixture(%{event_id: event.id, user_id: user.id})

      ticket = Tiki.OrdersFixtures.ticket_fixture(%{order_id: order.id, ticket_type_id: type.id})

      if details do
        Repo.insert!(%Tiki.Forms.Response{
          form_id: form.id,
          ticket_id: ticket.id,
          attendee_name: details.name,
          attendee_email: details.email
        })
      end

      ticket.id
    end

    adrian =
      ticket.(
        %{first_name: "Some", last_name: "Buyer"},
        %{name: "Adrian Salamon", email: "a.s@example.org"},
        ticket_type
      )

    no_details =
      ticket.(%{first_name: "Kim", last_name: "Lindqvist", email: "kim@kth.se"}, nil, other_type)

    scope = Scope.for(user: Tiki.AccountsFixtures.admin_user_fixture().id)

    %{
      scope: scope,
      event: event,
      ticket: ticket,
      ticket_type: ticket_type,
      other_type: other_type,
      adrian: adrian,
      no_details: no_details
    }
  end

  defp ids(ctx, params) do
    Orders.list_attendees(ctx.scope, ctx.event, params).entries |> Enum.map(& &1.id)
  end

  defp search(ctx, term), do: ids(ctx, %{"q" => term})

  test "lists the event's tickets, newest first, with the attendee's name and email", ctx do
    page = Orders.list_attendees(ctx.scope, ctx.event)

    assert Enum.map(page.entries, & &1.id) == [ctx.no_details, ctx.adrian]
    assert page.total_count == 2
    assert %{name: "Adrian Salamon", email: "a.s@example.org"} = List.last(page.entries)
  end

  test "is empty for a scope that may not view the event", ctx do
    scope = Scope.for(user: Tiki.AccountsFixtures.user_fixture().id)

    assert %{entries: [], total_count: 0} = Orders.list_attendees(scope, ctx.event)
  end

  test "filters by ticket types, ignoring ids that aren't ticket types", ctx do
    assert ids(ctx, %{"ticket_type" => ctx.ticket_type.id}) == [ctx.adrian]

    assert ids(ctx, %{"ticket_type" => "#{ctx.ticket_type.id},#{ctx.other_type.id}"}) ==
             [ctx.no_details, ctx.adrian]

    assert ids(ctx, %{"ticket_type" => "nope,#{ctx.other_type.id}"}) == [ctx.no_details]
  end

  test "filters by checked in or not", ctx do
    {:ok, _} = Orders.toggle_check_in(ctx.event.id, ctx.adrian)

    assert ids(ctx, %{"checked_in" => "yes"}) == [ctx.adrian]
    assert ids(ctx, %{"checked_in" => "no"}) == [ctx.no_details]
  end

  test "filters by details filled in or missing", ctx do
    assert ids(ctx, %{"details" => "filled"}) == [ctx.adrian]
    assert ids(ctx, %{"details" => "missing"}) == [ctx.no_details]
  end

  describe "sort" do
    test "by attendee name, the buyer's without details", ctx do
      # Adrian Salamon, Kim Lindqvist
      assert ids(ctx, %{"sort" => "name"}) == [ctx.adrian, ctx.no_details]
      assert ids(ctx, %{"sort" => "-name"}) == [ctx.no_details, ctx.adrian]
    end

    test "by check-in time, the ones not checked in last both ways", ctx do
      {:ok, _} = Orders.toggle_check_in(ctx.event.id, ctx.no_details)

      assert ids(ctx, %{"sort" => "checked_in"}) == [ctx.no_details, ctx.adrian]
      assert ids(ctx, %{"sort" => "-checked_in"}) == [ctx.no_details, ctx.adrian]
    end

    test "wins over the best match when searching, and unknown sorts are ignored", ctx do
      # "." is in both emails; the best match would be the newest
      assert ids(ctx, %{"q" => "."}) == [ctx.no_details, ctx.adrian]
      assert ids(ctx, %{"q" => ".", "sort" => "name"}) == [ctx.adrian, ctx.no_details]
      assert ids(ctx, %{"sort" => "email"}) == [ctx.no_details, ctx.adrian]
    end
  end

  describe "search" do
    test "matches the attendee name from the ticket's details", ctx do
      assert search(ctx, "Adrian Salamon") == [ctx.adrian]
      assert search(ctx, "salamon") == [ctx.adrian]
    end

    test "matches a short start of a name, and small typos", ctx do
      assert search(ctx, "Ad") == [ctx.adrian]
      assert search(ctx, "Adr") == [ctx.adrian]
      assert search(ctx, "Adrain") == [ctx.adrian]
    end

    test "falls back to the buyer's name when the ticket has no details", ctx do
      assert search(ctx, "Lindqvist") == [ctx.no_details]
      # the buyer's name is not used once the ticket has details
      assert search(ctx, "Some Buyer") == []
    end

    test "matches part of the attendee or buyer email", ctx do
      assert search(ctx, "a.s@example") == [ctx.adrian]
      assert search(ctx, "kth.se") == [ctx.no_details]
    end

    test "treats % and _ in the search term literally", ctx do
      assert search(ctx, "%") == []
      assert search(ctx, "_") == []
    end

    test "puts the best match first", ctx do
      newer =
        ctx.ticket.(%{first_name: "Adriana", last_name: "Salamonsson"}, nil, ctx.ticket_type)

      assert search(ctx, "Adrian Salamon") == [ctx.adrian, newer]
    end
  end
end
