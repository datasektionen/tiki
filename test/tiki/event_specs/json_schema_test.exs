defmodule Tiki.EventSpecs.JsonSchemaTest do
  use Tiki.DataCase, async: true

  alias Tiki.EventSpecs
  alias Tiki.EventSpecs.JsonSchema

  test "exported specs match the schema" do
    team = Tiki.TeamsFixtures.team_fixture()
    user = Tiki.AccountsFixtures.user_fixture()
    Tiki.Repo.insert!(%Tiki.Teams.Membership{user_id: user.id, team_id: team.id, role: :admin})
    scope = Tiki.Accounts.Scope.for_user(user) |> Tiki.Accounts.Scope.put_team(team)

    {:ok, event} = EventSpecs.create_event(scope, spec())
    {:ok, exported} = EventSpecs.export(scope, event)

    assert validate(exported |> EventSpecs.to_json() |> Jason.decode!()) == []
  end

  test "hand-written specs with import-only fields match the schema" do
    assert validate(spec()) == []
  end

  test "invalid specs don't match the schema" do
    spec =
      spec()
      |> put_in(["event", "colour"], "red")
      |> update_in(
        ["forms", "food", "questions", Access.at(0)],
        &Map.put(&1, "type", "attendee_name")
      )
      |> update_in(["batches", Access.at(0)], &Map.delete(&1, "max_size"))

    assert Enum.sort(validate(spec)) == [
             "batches[0]: missing max_size",
             "event: unknown key colour",
             "forms.food.questions[0].type: not one of the allowed values"
           ]
  end

  defp spec do
    %{
      "version" => 1,
      "event" => %{
        "name" => "Party",
        "name_sv" => "Fest",
        "description" => "d",
        "description_sv" => "d",
        "start_time" => "2026-08-28T18:00:00+02:00",
        "default_form" => "default"
      },
      "forms" => %{
        "default" => %{"name" => "Default", "description" => "d"},
        "food" => %{
          "name" => "Food",
          "description" => "f",
          "questions" => [
            %{
              "type" => "select",
              "name" => "Food",
              "name_sv" => "Mat",
              "options" => [%{"label" => "Vegan", "label_sv" => "Vegansk"}]
            }
          ]
        }
      },
      "promo_codes" => %{"group-1" => %{"name" => "Group 1"}},
      "batches" => [
        %{
          "name" => "Groups",
          "max_size" => 24,
          "sub_batches" => [
            %{
              "name" => "Group 1",
              "max_size" => 12,
              "ticket_types" => [
                %{
                  "name" => "Ticket",
                  "name_sv" => "Biljett",
                  "description" => "d",
                  "description_sv" => "d",
                  "price" => 100,
                  "form" => "food",
                  "restricted" => true,
                  "promo_codes" => ["group-1"]
                }
              ]
            }
          ],
          "releases" => [
            %{
              "name" => "Release",
              "name_sv" => "Släpp",
              "opens_at" => "2026-08-20T12:00:00+02:00",
              "signup_window_minutes" => 60,
              "purchase_window_minutes" => 30,
              "max_tickets_per_order" => 1
            }
          ]
        }
      ]
    }
  end

  # A minimal validator for the JSON Schema keywords the generated schema
  # uses. Returns a list of "path: problem" strings.
  defp validate(data), do: validate(data, JsonSchema.schema(), "", JsonSchema.schema())

  defp validate(data, %{"$ref" => "#/$defs/" <> name}, path, root),
    do: validate(data, root["$defs"][name], path, root)

  defp validate(data, schema, path, root) do
    Enum.flat_map(schema, fn
      {"type", types} ->
        if Enum.any?(List.wrap(types), &type?(data, &1)),
          do: [],
          else: ["#{path}: not #{inspect(types)}"]

      {"enum", values} ->
        if data in values, do: [], else: ["#{path}: not one of the allowed values"]

      {"const", value} ->
        if data == value, do: [], else: ["#{path}: not #{inspect(value)}"]

      {"required", keys} when is_map(data) ->
        for key <- keys, not Map.has_key?(data, key), do: "#{path}: missing #{key}"

      {"properties", properties} when is_map(data) ->
        for {key, value} <- data,
            Map.has_key?(properties, key),
            error <- validate(value, properties[key], join(path, key), root),
            do: error

      {"additionalProperties", false} when is_map(data) ->
        for key <- Map.keys(data),
            not Map.has_key?(schema["properties"], key),
            do: "#{path}: unknown key #{key}"

      {"additionalProperties", item_schema} when is_map(data) and is_map(item_schema) ->
        Enum.flat_map(data, fn {key, value} ->
          validate(value, item_schema, join(path, key), root)
        end)

      {"items", item_schema} when is_list(data) ->
        data
        |> Enum.with_index()
        |> Enum.flat_map(fn {item, i} -> validate(item, item_schema, "#{path}[#{i}]", root) end)

      {"minimum", min} when is_number(data) ->
        if data >= min, do: [], else: ["#{path}: below #{min}"]

      {"exclusiveMinimum", min} when is_number(data) ->
        if data > min, do: [], else: ["#{path}: not above #{min}"]

      _ ->
        []
    end)
  end

  defp type?(data, "object"), do: is_map(data)
  defp type?(data, "array"), do: is_list(data)
  defp type?(data, "string"), do: is_binary(data)
  defp type?(data, "integer"), do: is_integer(data)
  defp type?(data, "boolean"), do: is_boolean(data)
  defp type?(data, "null"), do: is_nil(data)

  defp join("", key), do: key
  defp join(path, key), do: "#{path}.#{key}"
end
