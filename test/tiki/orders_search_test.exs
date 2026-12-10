defmodule Tiki.OrdersSearchTest do
  @moduledoc "Searching the attendees of an event (Orders.list_tickets_for_event/2 with :query)."
  use Tiki.DataCase

  alias Tiki.Orders

  setup do
    event = Tiki.EventsFixtures.event_fixture()
    batch = Tiki.TicketsFixtures.ticket_batch_fixture(%{event_id: event.id})
    ticket_type = Tiki.TicketsFixtures.ticket_type_fixture(%{batch_id: batch.id})
    form = Tiki.FormsFixtures.form_fixture()

    ticket = fn buyer, details ->
      user =
        Tiki.AccountsFixtures.user_fixture()
        |> Ecto.Changeset.change(buyer)
        |> Repo.update!()

      order = Tiki.OrdersFixtures.order_fixture(%{event_id: event.id, user_id: user.id})

      ticket =
        Tiki.OrdersFixtures.ticket_fixture(%{order_id: order.id, ticket_type_id: ticket_type.id})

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
      ticket.(%{first_name: "Some", last_name: "Buyer"}, %{
        name: "Adrian Salamon",
        email: "a.s@example.org"
      })

    no_details = ticket.(%{first_name: "Kim", last_name: "Lindqvist", email: "kim@kth.se"}, nil)

    %{event: event, adrian: adrian, no_details: no_details}
  end

  defp search(event, term, opts \\ []) do
    event.id
    |> Orders.list_tickets_for_event(Keyword.merge([query: term], opts))
    |> Enum.map(& &1.id)
  end

  test "matches the attendee name from the ticket's details", %{event: event, adrian: adrian} do
    assert search(event, "Adrian Salamon") == [adrian]
    assert search(event, "salamon") == [adrian]
  end

  test "matches a short start of a name, and small typos", %{event: event, adrian: adrian} do
    assert search(event, "Ad") == [adrian]
    assert search(event, "Adr") == [adrian]
    assert search(event, "Adrain") == [adrian]
  end

  test "falls back to the buyer's name when the ticket has no details", ctx do
    assert search(ctx.event, "Lindqvist") == [ctx.no_details]
    # the buyer's name is not used once the ticket has details
    assert search(ctx.event, "Some Buyer") == []
  end

  test "matches part of the attendee or buyer email", ctx do
    assert search(ctx.event, "a.s@example") == [ctx.adrian]
    assert search(ctx.event, "kth.se") == [ctx.no_details]
  end

  test "treats % and _ in the search term literally", %{event: event} do
    assert search(event, "%") == []
    assert search(event, "_") == []
  end

  test "returns nothing for an unrelated term", %{event: event} do
    assert search(event, "xyzzy") == []
  end

  test "works with pagination, as the admin attendee pages use it", %{
    event: event,
    adrian: adrian
  } do
    %{entries: entries} =
      Orders.list_tickets_for_event(event.id, query: "Adr", limit: 10, paginate: %{after: nil})

    assert Enum.map(entries, & &1.id) == [adrian]
    assert [%{name: "Adrian Salamon", email: "a.s@example.org"}] = entries
  end
end
