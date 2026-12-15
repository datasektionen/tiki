defmodule Tiki.EventSpecs do
  @moduledoc """
  Export and import of an event's setup as an *event spec*: JSON without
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

  ## Import

  Import always creates a new, hidden event. The raw data is first rewritten,
  then decoded and written:

    1. `Tiki.EventSpecs.PromoCodes.resolve/1` fills in missing codes
    2. `Tiki.EventSpecs.Root.decode/1` checks structure, types and refs
    3. `Tiki.EventSpecs.Importer` writes it through the context functions

  `preview/2` runs all of it in a rolled back transaction, so it reports
  every error a real import would, and returns the rewritten spec, which
  imports as exactly what was previewed.

  Errors are `{path, {message, opts}}`, e.g.
  `{"batches[0].ticket_types[1].price", {"is invalid", [type: :integer, validation: :cast]}}`,
  with untranslated messages (`errors` gettext domain).
  """

  # Messages are returned untranslated; dgettext_noop marks them for extraction.
  use Gettext, backend: TikiWeb.Gettext

  import Ecto.Query, warn: false

  alias Tiki.Accounts.Scope
  alias Tiki.EventSpecs.Importer
  alias Tiki.EventSpecs.PromoCodes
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

  @doc """
  Checks a spec (JSON or parsed data) without writing anything.

      iex> preview(scope, json)
      {:ok, %{spec: %{...}, summary: %{TicketType => 24, ...}}}

  Pass the returned `spec` to `create_event/2` to create what was
  previewed. `summary` counts the entries per schema.
  """
  def preview(%Scope{} = scope, spec) do
    with :ok <- authorize_create(scope),
         {:ok, data, decoded} <- prepare(spec),
         {:error, :preview} <-
           Repo.transact(fn ->
             with {:ok, _event} <- Importer.run(scope, decoded), do: {:error, :preview}
           end) do
      {:ok, %{spec: data, summary: summary(data)}}
    end
  end

  @doc """
  Creates a hidden event in the scope's team from a spec, in one
  transaction. Requires `:event_create` on the team.
  """
  def create_event(%Scope{} = scope, spec) do
    with :ok <- authorize_create(scope),
         {:ok, _data, decoded} <- prepare(spec) do
      Repo.transact(fn -> Importer.run(scope, decoded) end)
    end
  end

  defp authorize_create(%Scope{team: nil}), do: {:error, :unauthorized}

  defp authorize_create(%Scope{} = scope),
    do: Tiki.Policy.authorize(:event_create, scope.user, scope.team)

  defp prepare(spec) do
    with {:ok, data} <- parse(spec),
         data = PromoCodes.resolve(data),
         {:ok, decoded} <- decode(data) do
      {:ok, data, decoded}
    end
  end

  defp parse(json) when is_binary(json) do
    case Jason.decode(json) do
      {:ok, data} ->
        {:ok, data}

      {:error, error} ->
        {:error,
         [
           {"",
            {dgettext_noop("errors", "is not valid JSON: %{reason}"),
             reason: Exception.message(error)}}
         ]}
    end
  end

  defp parse(data), do: {:ok, data}

  defdelegate decode(data), to: Root

  defp summary(data), do: data |> Root.entries() |> Enum.frequencies_by(& &1.schema)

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
