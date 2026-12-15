defmodule Tiki.EventSpecs do
  @moduledoc """
  Export of an event's setup as an *event spec*: JSON without
  database ids, where references are local keys.

      {
        "version": 1,
        "event": {"name": "...", "default_form": "default", ...},
        "forms": {"default": {"name": "...", "questions": [...]}},
        "promo_codes": {"group-1": {"code": "GROUP1", "name": "Group 1"}},
        "batches": [{"name": "...", "sub_batches": [...], "ticket_types": [...], "releases": [...]}]
      }

  Sales, orders and draw state are never exported, nor are archived questions
  and options. The sections are defined in `Tiki.EventSpecs.Root`, and what
  each schema writes in `@derive Tiki.EventSpec` (see `Tiki.EventSpec`).
  """

  import Ecto.Query, warn: false

  alias Tiki.Accounts.Scope
  alias Tiki.EventSpecs.Root
  alias Tiki.Events.Event
  alias Tiki.Forms.Form
  alias Tiki.PromoCodes.PromoCode
  alias Tiki.Repo
  alias Tiki.Tickets.TicketBatch

  defdelegate version, to: Root

  @doc """
  Exports an event as spec data. Requires `:event_manage`, since a spec
  contains the promo codes.
  """
  def export(%Scope{} = scope, %Event{} = event) do
    with :ok <- Tiki.Policy.authorize(:event_manage, scope.user, event) do
      {:ok, build(event)}
    end
  end

  def to_json(spec), do: Jason.encode!(spec, pretty: true)

  def filename(%Event{} = event) do
    "#{slugify(event.name, "event")}.tiki.json"
  end

  defp build(%Event{id: event_id} = event) do
    forms =
      Repo.all(
        from f in Form,
          where: f.event_id == ^event_id,
          order_by: [asc: f.id],
          preload: [:questions]
      )

    # The default form is keyed "default", so specs read the same across events.
    form_keys =
      forms
      |> Enum.sort_by(&(&1.id != event.default_form_id))
      |> keyed(fn form ->
        if form.id == event.default_form_id, do: "default", else: slugify(form.name, "form")
      end)

    promo_code_keys =
      Repo.all(from pc in PromoCode, where: pc.event_id == ^event_id, order_by: [asc: pc.id])
      |> keyed(&slugify(&1.name || &1.code, "promo-code"))

    Root.encode(%{
      event: event,
      forms: form_keys,
      promo_codes: promo_code_keys,
      batches: batch_tree(event_id)
    })
  end

  # Unique keys from base_key, suffixed -2, -3... on collision: [{struct, key}].
  defp keyed(structs, base_key) do
    {keyed, _taken} =
      Enum.map_reduce(structs, MapSet.new(), fn struct, taken ->
        key = unique_key(base_key.(struct), taken)
        {{struct, key}, MapSet.put(taken, key)}
      end)

    keyed
  end

  defp unique_key(base, taken, n \\ 1) do
    key = if n == 1, do: base, else: "#{base}-#{n}"
    if key in taken, do: unique_key(base, taken, n + 1), else: key
  end

  defp slugify(name, fallback) do
    slug =
      (name || "")
      |> String.normalize(:nfd)
      |> String.replace(~r/\p{Mn}/u, "")
      |> String.replace(~r/[^A-Za-z0-9]+/u, "-")
      |> String.trim("-")
      |> String.downcase()

    if slug == "", do: fallback, else: slug
  end

  # The root batches, with sub_batches nested.
  defp batch_tree(event_id) do
    batches =
      Repo.all(
        from b in TicketBatch,
          where: b.event_id == ^event_id,
          order_by: [asc: b.id],
          preload: [
            ticket_types:
              ^from(tt in Tiki.Tickets.TicketType,
                order_by: [tt.inserted_at, tt.id],
                preload: :promo_codes
              ),
            releases: ^from(r in Tiki.Releases.Release, order_by: [r.opens_at, r.inserted_at])
          ]
      )

    by_parent = Enum.group_by(batches, & &1.parent_batch_id)
    nest(Map.get(by_parent, nil, []), by_parent)
  end

  defp nest(batches, by_parent) do
    Enum.map(batches, fn batch ->
      %{batch | sub_batches: nest(Map.get(by_parent, batch.id, []), by_parent)}
    end)
  end
end
