defmodule Tiki.Forms.AnswerQuery do
  @moduledoc """
  Query pieces over the answers of form responses, for a query with the response
  as the named binding `:response` (left joined: tickets without details have
  none).

  A response stores its answers as `[{"question_id": 96, "values": [...]}]`: a
  select or multi select holds option ids, and maybe one free text written under
  "Other"; a text question holds the text; a checkbox `["true"]` or nothing.
  Free text is compared ignoring case and surrounding spaces. Lower case is ICU's
  (`COLLATE "und-x-icu"`), so å, ä and ö fold whatever the database's locale,
  like `String.downcase/1` here.
  """
  import Ecto.Query

  alias Tiki.Forms.Question

  @doc """
  Keeps the rows whose answer to each question in `by_question`
  (`%{question_id => [value]}`) has any of the values. Questions that aren't ids,
  and values that are empty or not text, are ignored.
  """
  def filter(query, by_question) when is_map(by_question) do
    Enum.reduce(by_question, query, fn {question_id, values}, query ->
      values =
        for value <- List.wrap(values),
            is_binary(value),
            value = normalize(value),
            value != "",
            do: value

      with {question_id, ""} <- Integer.parse(to_string(question_id)), [_ | _] <- values do
        where(
          query,
          [response: r],
          fragment(
            """
            EXISTS (SELECT 1 FROM jsonb_array_elements(?) a,
                                  jsonb_array_elements_text(a -> 'values') v
                    WHERE (a ->> 'question_id')::bigint = ? AND lower(btrim(v) COLLATE "und-x-icu") = ANY(?))
            """,
            r.answers,
            ^question_id,
            ^values
          )
        )
      else
        _ -> query
      end
    end)
  end

  def filter(query, _by_question), do: query

  @doc """
  How to sort by the answer to `question`, as `order_by` expressions in
  `direction`. Choices in the order of the question's options, then "Other"
  answers by their text; text by the text; a checkbox ticked or not. Rows
  without an answer come last in ascending order.
  """
  def order(direction, %Question{type: type} = question)
      when type in [:select, :multi_select] do
    option_ids = Enum.map(question.options, &String.downcase(&1.id))

    [
      {direction,
       dynamic(
         [response: r],
         fragment(
           """
           (SELECT min(array_position(?::text[], lower(v)))
              FROM jsonb_array_elements(?) a, jsonb_array_elements_text(a -> 'values') v
             WHERE (a ->> 'question_id')::bigint = ?)
           """,
           ^option_ids,
           r.answers,
           ^question.id
         )
       )},
      {direction, first_value(question)}
    ]
  end

  def order(direction, %Question{type: :checkbox} = question) do
    [
      {direction,
       dynamic(
         [response: r],
         fragment(
           "COALESCE((SELECT a -> 'values' ->> 0 FROM jsonb_array_elements(?) a WHERE (a ->> 'question_id')::bigint = ?) = 'true', false)",
           r.answers,
           ^question.id
         )
       )}
    ]
  end

  def order(direction, %Question{} = question), do: [{direction, first_value(question)}]

  # the first value of the answer, lower case, nil if there's none
  defp first_value(question) do
    dynamic(
      [response: r],
      fragment(
        "(SELECT NULLIF(lower(btrim(a -> 'values' ->> 0) COLLATE \"und-x-icu\"), '') FROM jsonb_array_elements(?) a WHERE (a ->> 'question_id')::bigint = ?)",
        r.answers,
        ^question.id
      )
    )
  end

  @doc """
  Counts the values answered to the question with `question_id` in the rows of
  `query`, as `[{value, label, count}]`: `value` in lower case, and `label` its
  most common spelling.
  """
  def count(query, question_id) do
    query
    |> exclude(:preload)
    |> exclude(:select)
    |> exclude(:order_by)
    |> join(:cross, [response: r], a in fragment("jsonb_array_elements(?)", r.answers),
      as: :answer
    )
    |> join(:cross, [answer: a], v in fragment("jsonb_array_elements_text(? -> 'values')", a),
      as: :value
    )
    |> where([answer: a], fragment("(? ->> 'question_id')::bigint", a) == ^question_id)
    |> where([value: v], fragment("btrim(?)", v.value) != "")
    |> group_by([value: v], fragment(~s|lower(btrim(?) COLLATE "und-x-icu")|, v.value))
    |> select([value: v], {
      fragment(~s|lower(btrim(?) COLLATE "und-x-icu")|, v.value),
      fragment("mode() WITHIN GROUP (ORDER BY btrim(?))", v.value),
      count()
    })
  end

  # a value as it's compared: trimmed, in lower case
  defp normalize(value), do: value |> to_string() |> String.trim() |> String.downcase()
end
