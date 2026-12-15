defmodule Tiki.EventSpecs.ImportTest do
  use Tiki.DataCase, async: true

  alias Tiki.EventSpecs
  alias Tiki.Repo

  setup do
    team = Tiki.TeamsFixtures.team_fixture()
    user = Tiki.AccountsFixtures.user_fixture()

    Repo.insert!(%Tiki.Teams.Membership{user_id: user.id, team_id: team.id, role: :admin})

    %{scope: Tiki.Accounts.Scope.for_user(user) |> Tiki.Accounts.Scope.put_team(team)}
  end

  defp ticket_type(attrs) do
    Map.merge(
      %{
        "name" => "Ticket",
        "name_sv" => "Biljett",
        "description" => "A ticket",
        "description_sv" => "En biljett",
        "price" => 100
      },
      attrs
    )
  end

  # The reception party case: a parent batch with groups, an alcohol and an
  # alcohol-free ticket per group sharing one generated promo code.
  defp reception_spec(groups \\ 3) do
    %{
      "version" => 1,
      "event" => %{
        "name" => "Reception party",
        "name_sv" => "Mottagningsfest",
        "description" => "Party",
        "description_sv" => "Fest",
        "start_time" => "2026-08-28T18:00:00+02:00",
        "location" => "Nymble",
        "is_hidden" => false
      },
      "promo_codes" =>
        Map.new(1..groups, fn i ->
          {"group-#{i}", %{"name" => "Group #{i}"}}
        end),
      "batches" => [
        %{
          "name" => "Groups",
          "max_size" => groups * 12,
          "sub_batches" =>
            for i <- 1..groups do
              %{
                "name" => "Group #{i}",
                "max_size" => 12,
                "ticket_types" => [
                  ticket_type(%{
                    "name" => "Alcohol",
                    "restricted" => true,
                    "promo_codes" => ["group-#{i}"]
                  }),
                  ticket_type(%{
                    "name" => "Alcohol-free",
                    "restricted" => true,
                    "promo_codes" => ["group-#{i}"]
                  })
                ]
              }
            end,
          "releases" => [
            %{
              "name" => "Release",
              "name_sv" => "Släpp",
              "opens_at" => "2026-08-20T12:00:00+02:00",
              "signup_window_minutes" => 60,
              "purchase_window_minutes" => 30
            }
          ]
        }
      ]
    }
  end

  defp count(schema), do: Repo.aggregate(schema, :count)

  # Errors as sorted {path, message}, without the message opts.
  defp messages(errors),
    do: errors |> Enum.map(fn {path, {msg, _}} -> {path, msg} end) |> Enum.sort()

  defp exported(event) do
    {:ok, spec} = EventSpecs.export(Tiki.FormsFixtures.manager_scope(event), event)
    spec |> EventSpecs.to_json() |> Jason.decode!()
  end

  describe "create_event/3" do
    test "creates the reception party with a shared code per group", %{scope: scope} do
      assert {:ok, event} = EventSpecs.create_event(scope, Jason.encode!(reception_spec()))

      assert %{
               "event" => %{"is_hidden" => true},
               "promo_codes" => promo_codes,
               "batches" => [groups]
             } = exported(event)

      assert %{"releases" => [_], "sub_batches" => sub_batches} = groups
      assert length(sub_batches) == 3

      codes = for {_key, %{"code" => code}} <- promo_codes, do: code
      assert length(Enum.uniq(codes)) == 3
      assert Enum.all?(codes, &(&1 =~ ~r/^[A-Z2-9]{6}$/))

      for %{"name" => "Group " <> _, "ticket_types" => [alcohol, alcohol_free]} <- sub_batches do
        assert %{"restricted" => true, "promo_codes" => [key]} = alcohol
        assert alcohol_free["promo_codes"] == [key]
        assert %{"name" => "Group " <> _} = promo_codes[key]
      end

      # The ticket types are really unlocked by the codes.
      for {_key, %{"code" => code}} <- promo_codes do
        assert MapSet.size(Tiki.PromoCodes.unlocked_ticket_type_ids(event.id, [code])) == 2
      end
    end

    test "a promo code can unlock no ticket types, or ticket types in several batches",
         %{scope: scope} do
      spec =
        reception_spec(2)
        |> put_in(["promo_codes", "unused"], %{"code" => "UNUSED"})
        |> put_in(["promo_codes", "all"], %{"code" => "ALLGROUPS"})
        |> update_in(["batches", Access.at(0), "sub_batches", Access.all(), "ticket_types"], fn
          [alcohol, alcohol_free] ->
            [Map.update!(alcohol, "promo_codes", &["all" | &1]), alcohol_free]
        end)

      {:ok, event} = EventSpecs.create_event(scope, spec)

      assert MapSet.size(Tiki.PromoCodes.unlocked_ticket_type_ids(event.id, ["allgroups"])) == 2
      assert MapSet.size(Tiki.PromoCodes.unlocked_ticket_type_ids(event.id, ["UNUSED"])) == 0
      assert Tiki.PromoCodes.valid_code?(event.id, "unused")

      {:ok, copy} = EventSpecs.create_event(scope, exported(event))
      assert exported(copy) == exported(event)
    end

    test "export, import, export gives the same spec", %{scope: scope} do
      {:ok, original} = EventSpecs.create_event(scope, reception_spec())
      spec = exported(original)

      assert {:ok, copy} = EventSpecs.create_event(scope, spec)
      assert copy.id != original.id
      assert exported(copy) == spec
    end

    test "round trips forms, questions and form references", %{scope: scope} do
      spec =
        reception_spec(1)
        |> put_in(["event", "default_form"], "default")
        |> Map.put("forms", %{
          "default" => %{"name" => "Default", "description" => "d", "description_sv" => "d"},
          "food" => %{
            "name" => "Food",
            "description" => "f",
            "description_sv" => "f",
            "questions" => [
              %{
                "type" => "select",
                "name" => "Food",
                "name_sv" => "Mat",
                "required" => true,
                "allow_other" => true,
                "options" => [%{"label" => "Vegan", "label_sv" => "Vegansk"}]
              },
              %{
                "type" => "text",
                "name" => "Allergies",
                "name_sv" => "Allergier",
                "sensitive" => true,
                "purpose" => "For the caterer",
                "purpose_sv" => "Till cateringen"
              }
            ]
          }
        })
        |> update_in(["batches", Access.at(0), "sub_batches", Access.at(0), "ticket_types"], fn
          [first, second] -> [Map.put(first, "form", "food"), second]
        end)

      {:ok, event} = EventSpecs.create_event(scope, spec)
      exported = exported(event)

      assert %{"default" => %{"name" => "Default"}, "food" => food} = exported["forms"]

      assert [
               %{"type" => "select", "options" => [_], "sensitive" => false},
               %{
                 "type" => "text",
                 "sensitive" => true,
                 "purpose" => "For the caterer",
                 "purpose_sv" => "Till cateringen"
               }
             ] = food["questions"]

      [%{"sub_batches" => [%{"ticket_types" => [first, second]}]}] = exported["batches"]
      assert first["form"] == "food"
      # A ticket type without a form gets the default form.
      assert second["form"] == "default"

      {:ok, copy} = EventSpecs.create_event(scope, exported)
      assert exported(copy) == exported
    end

    test "accepts naive times as Stockholm time", %{scope: scope} do
      spec = put_in(reception_spec(1), ["event", "start_time"], "2026-12-01T18:00:00")

      {:ok, event} = EventSpecs.create_event(scope, spec)
      assert exported(event)["event"]["start_time"] == "2026-12-01T18:00:00+01:00"
    end

    test "reports structure and type errors with paths, and writes nothing", %{scope: scope} do
      spec =
        reception_spec(1)
        |> Map.put("extra", true)
        |> put_in(["event", "colour"], "red")
        |> update_in(["batches", Access.at(0)], &Map.put(&1, "max_size", "lots"))
        |> update_in(
          ["batches", Access.at(0), "sub_batches", Access.at(0), "ticket_types", Access.at(1)],
          &Map.put(&1, "price", "free")
        )

      events = count(Tiki.Events.Event)

      assert {:error, errors} = EventSpecs.create_event(scope, spec)

      assert messages(errors) == [
               {"batches[0].max_size", "is invalid"},
               {"batches[0].sub_batches[0].ticket_types[1].price", "is invalid"},
               {"event.colour", "is not a known field"},
               {"extra", "is not a known field"}
             ]

      assert count(Tiki.Events.Event) == events
    end

    test "is atomic: a validation error late in the spec writes nothing", %{scope: scope} do
      spec =
        update_in(
          reception_spec(2),
          ["batches", Access.at(0), "sub_batches", Access.at(1), "ticket_types", Access.at(0)],
          &Map.delete(&1, "name")
        )

      counts = Enum.map([Tiki.Events.Event, Tiki.Tickets.TicketBatch, Oban.Job], &count/1)

      assert {:error, [{"batches[0].sub_batches[1].ticket_types[0].name", {"can't be blank", _}}]} =
               EventSpecs.create_event(scope, spec)

      assert Enum.map([Tiki.Events.Event, Tiki.Tickets.TicketBatch, Oban.Job], &count/1) == counts
    end

    test "reports unknown form references", %{scope: scope} do
      spec =
        update_in(
          reception_spec(1),
          ["batches", Access.at(0), "sub_batches", Access.at(0), "ticket_types", Access.at(0)],
          &Map.put(&1, "form", "missing")
        )

      assert {:error,
              [
                {"batches[0].sub_batches[0].ticket_types[0].form",
                 {"%{key} is not in %{section}", [key: "missing", section: :forms]}}
              ]} = EventSpecs.create_event(scope, spec)

      spec = put_in(reception_spec(1), ["event", "default_form"], "missing")
      assert {:error, [{"event.default_form", _}]} = EventSpecs.create_event(scope, spec)
    end

    test "reports unknown promo code references", %{scope: scope} do
      spec =
        update_in(
          reception_spec(1),
          ["batches", Access.at(0), "sub_batches", Access.at(0), "ticket_types", Access.at(1)],
          &Map.put(&1, "promo_codes", ["group-1", "missing"])
        )

      assert {:error,
              [
                {"batches[0].sub_batches[0].ticket_types[1].promo_codes",
                 {"%{key} is not in %{section}", [key: "missing", section: :promo_codes]}}
              ]} = EventSpecs.create_event(scope, spec)
    end

    test "reports malformed promo codes", %{scope: scope} do
      spec =
        reception_spec(1)
        |> put_in(["promo_codes", "group-1", "colour"], "red")
        |> update_in(
          ["batches", Access.at(0), "sub_batches", Access.at(0), "ticket_types", Access.at(0)],
          &Map.put(&1, "promo_codes", "group-1")
        )

      assert {:error, errors} = EventSpecs.create_event(scope, spec)

      assert messages(errors) == [
               {"batches[0].sub_batches[0].ticket_types[0].promo_codes",
                "must be a list of strings"},
               {"promo_codes.group-1.colour", "is not a known field"}
             ]

      assert {:error, [{"promo_codes", {"must be an object", []}}]} =
               EventSpecs.create_event(scope, %{reception_spec(1) | "promo_codes" => []})
    end

    test "reports promo codes that clash", %{scope: scope} do
      spec =
        reception_spec(2)
        |> put_in(["promo_codes", "group-1", "code"], "SAME")
        |> put_in(["promo_codes", "group-2", "code"], "same")

      assert {:error, [{"promo_codes.group-2.code", {"already exists for this event", _}}]} =
               EventSpecs.create_event(scope, spec)
    end

    test "checks the version", %{scope: scope} do
      assert {:error, [{"version", {"must be %{version}", [version: 1]}}]} =
               EventSpecs.create_event(scope, %{reception_spec() | "version" => 2})

      assert {:error, [{"version", {"is required", []}}]} =
               EventSpecs.create_event(scope, Map.delete(reception_spec(), "version"))
    end

    test "reports invalid JSON", %{scope: scope} do
      assert {:error, [{"", {"is not valid JSON: %{reason}", [reason: _]}}]} =
               EventSpecs.create_event(scope, "{")
    end

    test "requires :event_create on the team", %{scope: scope} do
      member = Tiki.AccountsFixtures.user_fixture()

      Repo.insert!(%Tiki.Teams.Membership{
        user_id: member.id,
        team_id: scope.team.id,
        role: :member
      })

      member_scope = %{scope | user: member}
      assert {:error, :unauthorized} = EventSpecs.create_event(member_scope, reception_spec())
      assert {:error, :unauthorized} = EventSpecs.preview(member_scope, reception_spec())

      assert {:error, :unauthorized} =
               EventSpecs.create_event(%{scope | team: nil}, reception_spec())
    end
  end

  describe "preview/3" do
    test "summarizes the spec and writes nothing", %{scope: scope} do
      events = count(Tiki.Events.Event)

      assert {:ok, %{summary: summary, spec: resolved}} =
               EventSpecs.preview(scope, reception_spec(12))

      assert count(Tiki.Events.Event) == events

      assert summary == %{
               Tiki.Events.Event => 1,
               Tiki.Tickets.TicketBatch => 13,
               Tiki.Tickets.TicketType => 24,
               Tiki.Releases.Release => 1,
               Tiki.PromoCodes.PromoCode => 12
             }

      codes = for {_key, %{"code" => code}} <- resolved["promo_codes"], do: code
      assert length(codes) == 12

      # Creating from the resolved spec uses the codes shown in the preview.
      {:ok, event} = EventSpecs.create_event(scope, resolved)
      %{"promo_codes" => promo_codes} = exported(event)

      assert Enum.sort(for {_key, %{"code" => code}} <- promo_codes, do: code) == Enum.sort(codes)
    end

    test "warns about offsets that aren't Stockholm's", %{scope: scope} do
      spec = put_in(reception_spec(1), ["event", "start_time"], "2026-11-20T18:00:00+02:00")

      assert {:ok, %{warnings: warnings}} = EventSpecs.preview(scope, spec)

      assert [{"event.start_time", {_message, opts}}] = warnings

      assert opts == [
               written: "18:00+02:00",
               date: "2026-11-20",
               local: "17:00",
               expected: "+01:00"
             ]

      assert {:ok, %{warnings: []}} = EventSpecs.preview(scope, reception_spec(1))
    end

    test "start_date shifts every time by whole days in Stockholm time", %{scope: scope} do
      # From summer to winter time: 18:00 stays 18:00.
      opts = [start_date: ~D[2026-11-20]]
      assert {:ok, %{spec: resolved}} = EventSpecs.preview(scope, reception_spec(1), opts)
      # The previewed spec is already shifted.
      assert resolved["event"]["start_time"] == "2026-11-20T18:00:00+01:00"
      assert {:ok, event} = EventSpecs.create_event(scope, resolved)

      assert %{
               "event" => %{"start_time" => "2026-11-20T18:00:00+01:00"},
               "batches" => [%{"releases" => [%{"opens_at" => "2026-11-12T12:00:00+01:00"}]}]
             } = exported(event)
    end

    test "start_date only shifts time fields", %{scope: scope} do
      spec = put_in(reception_spec(1), ["event", "location"], "2026-08-28 18:00")

      assert {:ok, %{spec: resolved}} =
               EventSpecs.preview(scope, spec, start_date: ~D[2026-11-20])

      assert resolved["event"]["location"] == "2026-08-28 18:00"
    end

    test "start_date rejects times that fall into a DST gap", %{scope: scope} do
      spec =
        put_in(
          reception_spec(1),
          ["batches", Access.at(0), "releases", Access.at(0), "opens_at"],
          "2026-08-20T02:30:00+02:00"
        )

      # 2026-08-20 moves to 2027-03-28, when 02:30 doesn't exist.
      assert {:error,
              [{"batches[0].releases[0].opens_at", {"does not exist in Stockholm time", []}}]} =
               EventSpecs.preview(scope, spec, start_date: ~D[2027-04-05])
    end

    test "start_date takes summer time for the hour repeated when DST ends", %{scope: scope} do
      spec = put_in(reception_spec(1), ["event", "end_time"], "2026-08-29T02:30:00+02:00")

      # 2026-08-29 moves to 2026-10-25, when 02:30 happens twice.
      assert {:ok, %{spec: resolved}} =
               EventSpecs.preview(scope, spec, start_date: ~D[2026-10-24])

      assert resolved["event"]["end_time"] == "2026-10-25T02:30:00+02:00"
    end

    test "reports time fields that aren't times", %{scope: scope} do
      for value <- [1_756_396_800, %{}, true, [], "2026-08-xx 18:00"] do
        spec = put_in(reception_spec(1), ["event", "start_time"], value)

        assert {:error, [{"event.start_time", {"is invalid", _}}]} =
                 EventSpecs.preview(scope, spec, start_date: ~D[2026-11-20]),
               "#{inspect(value)}"
      end
    end

    test "reports a missing start_time when end_time is set", %{scope: scope} do
      spec =
        update_in(reception_spec(1), ["event"], fn event ->
          event |> Map.delete("start_time") |> Map.put("end_time", "2026-08-28T23:00:00+02:00")
        end)

      assert {:error, errors} = EventSpecs.preview(scope, spec)
      assert {"event.start_time", "can't be blank"} in messages(errors)
    end

    test "reports errors from the context functions", %{scope: scope} do
      spec =
        update_in(reception_spec(1), ["batches", Access.at(0), "releases", Access.at(0)], fn
          release -> Map.put(release, "max_tickets_per_order", 0)
        end)

      assert {:error,
              [
                {"batches[0].releases[0].max_tickets_per_order",
                 {"must be greater than %{number}", opts}}
              ]} = EventSpecs.preview(scope, spec)

      assert opts[:number] == 0
    end
  end
end
