defmodule Tiki.EventSpecs.Importer do
  @moduledoc """
  Writes a spec from `Tiki.EventSpecs.Root.decode/1` as a new event, through
  the context functions the admin UI uses, so their validations and side
  effects apply.

  Stops at the first error without undoing earlier writes, so it must run in
  a transaction.
  """

  alias Tiki.Accounts.Scope
  alias Tiki.Events
  alias Tiki.Forms
  alias Tiki.PromoCodes
  alias Tiki.Releases
  alias Tiki.Tickets

  def run(%Scope{} = scope, spec) do
    with {:ok, event} <- create_event(scope, spec.event),
         scope = Scope.put_event(scope, event),
         {:ok, form_ids} <- create_forms(scope, spec),
         {:ok, unlocks} <- create_batches(scope, spec.batches, nil, form_ids, %{}),
         {:ok, _} <- create_promo_codes(scope, spec.promo_codes, unlocks) do
      {:ok, event}
    end
  end

  # Imported events always start hidden, so nothing is public before it has
  # been checked.
  defp create_event(scope, node) do
    node.attrs
    |> Map.merge(%{team_id: scope.team.id, is_hidden: true})
    |> Events.create_event()
    |> at(node.path)
  end

  # Returns a map from form key to form id. Events.create_event/1 already made
  # a default form: the form that `event.default_form` names is written into
  # it. A ticket type without a form (key nil) gets the default form.
  defp create_forms(%Scope{event: event} = scope, spec) do
    default_key = spec.event.refs[:default_form]

    each(spec.forms, %{nil => event.default_form_id}, fn {key, node}, form_ids ->
      result =
        if key == default_key,
          do: Forms.update_form(scope, Forms.get_form!(event.default_form_id), to_attrs(node)),
          else: Forms.create_form(scope, event, to_attrs(node))

      with {:ok, form} <- at(result, node.path), do: {:ok, Map.put(form_ids, key, form.id)}
    end)
  end

  # Returns {:ok, unlocks}, where unlocks maps a promo code key to the ids of
  # the ticket types it unlocks.
  defp create_batches(scope, nodes, parent_batch_id, form_ids, unlocks) do
    each(nodes, unlocks, fn node, unlocks ->
      attrs = Map.put(node.attrs, :parent_batch_id, parent_batch_id)

      with {:ok, batch} <- scope |> Tickets.create_ticket_batch(attrs) |> at(node.path),
           {:ok, unlocks} <-
             each(node.children.ticket_types, unlocks, fn node, unlocks ->
               create_ticket_type(scope, node, batch, form_ids, unlocks)
             end),
           {:ok, unlocks} <-
             each(node.children.releases, unlocks, fn node, unlocks ->
               attrs = Map.put(node.attrs, :ticket_batch_id, batch.id)

               with {:ok, _} <- scope |> Releases.create_release(attrs) |> at(node.path),
                    do: {:ok, unlocks}
             end) do
        create_batches(scope, node.children.sub_batches, batch.id, form_ids, unlocks)
      end
    end)
  end

  defp create_ticket_type(scope, node, batch, form_ids, unlocks) do
    promo_keys = node.refs[:promo_codes] || []

    attrs =
      Map.merge(node.attrs, %{ticket_batch_id: batch.id, form_id: form_ids[node.refs[:form]]})

    with {:ok, ticket_type} <- scope |> Tickets.create_ticket_type(attrs) |> at(node.path) do
      {:ok,
       Enum.reduce(promo_keys, unlocks, fn key, unlocks ->
         Map.update(unlocks, key, [ticket_type.id], &[ticket_type.id | &1])
       end)}
    end
  end

  # Promo codes are created last, when the ticket types they unlock exist.
  defp create_promo_codes(scope, promo_codes, unlocks) do
    each(promo_codes, nil, fn {key, node}, _ ->
      attrs = Map.put(node.attrs, :ticket_type_ids, Enum.reverse(Map.get(unlocks, key, [])))
      scope |> PromoCodes.create_promo_code(attrs) |> at(node.path)
    end)
  end

  # Runs fun on each node with an accumulator, stopping at the first error.
  # fun returns {:ok, acc} or {:error, errors}.
  defp each(nodes, acc, fun) do
    Enum.reduce_while(nodes, {:ok, acc}, fn node, {:ok, acc} ->
      case fun.(node, acc) do
        {:ok, acc} -> {:cont, {:ok, acc}}
        {:error, _} = error -> {:halt, error}
      end
    end)
  end

  # Nested attrs for context functions that cast children themselves
  # (a form's questions and their options).
  defp to_attrs(node) do
    children = Map.new(node.children, fn {key, nodes} -> {key, Enum.map(nodes, &to_attrs/1)} end)
    Map.merge(node.attrs, children)
  end

  # Puts a node's spec path on a context function's errors.
  defp at({:ok, _} = ok, _path), do: ok

  defp at({:error, %Ecto.Changeset{} = changeset}, path),
    do: {:error, changeset |> Ecto.Changeset.traverse_errors(& &1) |> flatten(path)}

  # traverse_errors/2 nests errors of children:
  # %{questions: [%{}, %{name: [{"can't be blank", [validation: :required]}]}]}
  defp flatten(errors, path) when is_map(errors),
    do: Enum.flat_map(errors, fn {field, value} -> flatten(value, "#{path}.#{field}") end)

  defp flatten(list, path) when is_list(list) do
    list
    |> Enum.with_index()
    |> Enum.flat_map(fn
      {{message, _opts} = error, _i} when is_binary(message) -> [{path, error}]
      {nested, i} -> flatten(nested, "#{path}[#{i}]")
    end)
  end
end
