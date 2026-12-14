defmodule Tiki.PromoCodes do
  @moduledoc """
  Promo codes unlock restricted ticket types. A code belongs to one event and
  can unlock any number of that event's ticket types; a ticket type can be
  unlocked by any number of codes. Codes are case-insensitive.

  Visibility and enforcement both go through `unlocked_ticket_type_ids/2`.
  """

  use Gettext, backend: TikiWeb.Gettext
  import Ecto.Query, warn: false

  alias Tiki.Repo
  alias Tiki.Accounts.Scope
  alias Tiki.Events.Event
  alias Tiki.Policy
  alias Tiki.PromoCodes.PromoCode
  alias Tiki.Tickets.TicketType

  # No 0/O/1/I/L, so codes are easy to read out loud and type.
  @alphabet ~c"ABCDEFGHJKMNPQRSTUVWXYZ23456789"
  @code_length 6

  @doc """
  Lists the promo codes of an event, with their ticket types preloaded.
  """
  def list_promo_codes(event_id) do
    Repo.all(
      from pc in PromoCode,
        where: pc.event_id == ^event_id,
        order_by: [asc: pc.inserted_at],
        preload: :ticket_types
    )
  end

  @doc """
  Gets a promo code with its ticket types preloaded. Raises if not found.
  """
  def get_promo_code!(id), do: PromoCode |> Repo.get!(id) |> Repo.preload(:ticket_types)

  @doc """
  Creates a promo code for the scope's event. `attrs` may contain
  `"ticket_type_ids"`, which must all belong to that event.
  """
  def create_promo_code(%Scope{event: %Event{} = event} = scope, attrs) do
    with :ok <- Policy.authorize(:event_manage, scope.user, event) do
      %PromoCode{event_id: event.id, ticket_types: []}
      |> changeset(attrs)
      |> Repo.insert()
    end
  end

  @doc """
  Updates a promo code. Authorizes against the code's own event.
  """
  def update_promo_code(%Scope{} = scope, %PromoCode{} = promo_code, attrs) do
    with :ok <- authorize(scope, promo_code) do
      promo_code
      |> Repo.preload(:ticket_types)
      |> changeset(attrs)
      |> Repo.update()
    end
  end

  @doc """
  Deletes a promo code. Authorizes against the code's own event.
  """
  def delete_promo_code(%Scope{} = scope, %PromoCode{} = promo_code) do
    with :ok <- authorize(scope, promo_code) do
      Repo.delete(promo_code)
    end
  end

  @doc """
  Returns a changeset for form rendering. Does not touch ticket type links.
  """
  def change_promo_code(%PromoCode{} = promo_code, attrs \\ %{}) do
    PromoCode.changeset(promo_code, attrs)
  end

  @doc """
  Returns the ids of the ticket types that `codes` unlock for an event, as a
  `MapSet`. Matching is case-insensitive and ignores surrounding whitespace.
  """
  def unlocked_ticket_type_ids(_event_id, []), do: MapSet.new()

  def unlocked_ticket_type_ids(event_id, codes) when is_list(codes) do
    codes = normalize(codes)

    Repo.all(
      from pc in PromoCode,
        join: tt in assoc(pc, :ticket_types),
        where: pc.event_id == ^event_id and fragment("lower(?)", pc.code) in ^codes,
        select: tt.id,
        distinct: true
    )
    |> MapSet.new()
  end

  @doc """
  Returns true if `code` is a promo code of the event (case-insensitive).
  """
  def valid_code?(event_id, code) when is_binary(code) do
    code = code |> String.trim() |> String.downcase()

    Repo.exists?(
      from pc in PromoCode,
        where: pc.event_id == ^event_id and fragment("lower(?)", pc.code) == ^code
    )
  end

  @doc """
  Generates a random, readable 6-character code.
  """
  def generate_code do
    for _ <- 1..@code_length, into: "", do: <<Enum.random(@alphabet)>>
  end

  defp normalize(codes) do
    codes
    |> Enum.filter(&is_binary/1)
    |> Enum.map(&(&1 |> String.trim() |> String.downcase()))
    |> Enum.uniq()
  end

  defp changeset(%PromoCode{} = promo_code, attrs) do
    changeset = PromoCode.changeset(promo_code, attrs)

    case fetch_ticket_type_ids(attrs) do
      nil ->
        changeset

      ids ->
        ticket_types = event_ticket_types(promo_code.event_id, ids)

        if length(ticket_types) == length(ids) do
          Ecto.Changeset.put_assoc(changeset, :ticket_types, ticket_types)
        else
          Ecto.Changeset.add_error(changeset, :ticket_types, gettext("must belong to this event"))
        end
    end
  end

  defp fetch_ticket_type_ids(attrs) do
    case Map.get(attrs, "ticket_type_ids", Map.get(attrs, :ticket_type_ids)) do
      nil -> nil
      ids when is_list(ids) -> ids |> Enum.reject(&(&1 in [nil, ""])) |> Enum.uniq()
      _ -> []
    end
  end

  defp event_ticket_types(_event_id, []), do: []

  defp event_ticket_types(event_id, ids) do
    # Malformed ids are dropped here, so the length check in changeset/2 fails.
    ids = for id <- ids, {:ok, uuid} <- [Ecto.UUID.cast(id)], do: uuid

    Repo.all(
      from tt in TicketType,
        join: tb in assoc(tt, :ticket_batch),
        where: tt.id in ^ids and tb.event_id == ^event_id
    )
  end

  # Authorizes against the event the code belongs to, never one passed in by
  # the caller.
  defp authorize(%Scope{} = scope, %PromoCode{event_id: event_id}) do
    Policy.authorize(:event_manage, scope.user, Tiki.Events.get_event!(event_id))
  end
end
