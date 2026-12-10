defmodule TikiWeb.TicketFormRedirectController do
  @moduledoc """
  Redirects the old per-ticket form (`/tickets/:id/form`) to the attendee
  details page of the ticket's order, with that ticket open.
  """
  use TikiWeb, :controller

  def show(conn, %{"id" => ticket_id} = params) do
    case Ecto.UUID.cast(ticket_id) do
      {:ok, ticket_id} ->
        ticket = Tiki.Repo.get!(Tiki.Orders.Ticket, ticket_id)
        query = Map.take(params, ["return_to"]) |> Map.put("ticket", ticket.id)

        redirect(conn, to: ~p"/orders/#{ticket.order_id}/attendees?#{query}")

      :error ->
        raise Ecto.NoResultsError, queryable: Tiki.Orders.Ticket
    end
  end
end
