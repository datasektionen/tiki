defmodule Tiki.EventSpecsTest do
  use Tiki.DataCase, async: true

  import Tiki.EventsFixtures
  import Tiki.FormsFixtures

  alias Tiki.EventSpecs
  alias Tiki.Repo

  # A complex event: nested batches, a non-default form with an archived
  # option and question, ticket types with promo codes and a release.
  defp complex_event_fixture do
    event =
      event_fixture(%{
        name: "Reception party",
        start_time: ~U[2026-08-28 16:00:00Z],
        end_time: ~U[2026-08-28 23:00:00Z],
        image_url: "https://example.com/party.png",
        is_hidden: true,
        max_order_size: 2
      })

    scope =
      Tiki.Accounts.Scope.for(
        event: event.id,
        user: Tiki.AccountsFixtures.admin_user_fixture().id
      )

    {:ok, food} =
      Tiki.Forms.create_form(scope, event, %{
        name: "Food form",
        description: "Food",
        description_sv: "Mat",
        questions: [
          %{
            name: "Food preference",
            name_sv: "Matpreferens",
            type: "select",
            required: true,
            allow_other: true,
            options: [
              %{label: "None", label_sv: "Inga"},
              %{label: "Vegetarian", label_sv: "Vegetarisk"}
            ]
          },
          %{name: "Old question", name_sv: "Gammal fråga", type: "text"}
        ]
      })

    food = Tiki.Forms.get_form!(food.id)
    [select, old] = food.questions
    archive_option!(select, hd(select.options).id)
    archive_question!(old)

    # Legacy question type that can't be created any more.
    Repo.insert!(%Tiki.Forms.Question{
      form_id: food.id,
      name: "Name",
      name_sv: "Namn",
      type: :attendee_name,
      position: 5
    })

    {:ok, groups} = Tiki.Tickets.create_ticket_batch(scope, %{name: "Groups", max_size: 144})

    {:ok, group1} =
      Tiki.Tickets.create_ticket_batch(scope, %{
        name: "Group 1",
        max_size: 12,
        parent_batch_id: groups.id
      })

    {:ok, _external} = Tiki.Tickets.create_ticket_batch(scope, %{name: "External", max_size: 5})

    {:ok, alcohol} =
      Tiki.Tickets.create_ticket_type(scope, %{
        ticket_batch_id: group1.id,
        name: "Ticket (alcohol)",
        name_sv: "Biljett (alkohol)",
        description: "With alcohol",
        description_sv: "Med alkohol",
        price: 150,
        restricted: true,
        purchase_limit: 1,
        form_id: food.id,
        release_time: ~U[2026-11-20 17:00:00Z]
      })

    {:ok, _} =
      Tiki.PromoCodes.create_promo_code(scope, %{
        code: "GROUP1",
        name: "Group 1",
        ticket_type_ids: [alcohol.id]
      })

    {:ok, _} = Tiki.PromoCodes.create_promo_code(scope, %{code: "UNUSED"})

    {:ok, _} =
      Tiki.Releases.create_release(scope, %{
        name: "Main release",
        name_sv: "Släpp",
        opens_at: ~U[2026-08-20 10:00:00Z],
        signup_window_minutes: 60,
        purchase_window_minutes: 30,
        max_tickets_per_order: 1,
        ticket_batch_id: groups.id
      })

    event
  end

  defp export_json!(event) do
    {:ok, spec} = EventSpecs.export(manager_scope(event), event)
    spec |> EventSpecs.to_json() |> Jason.decode!()
  end

  describe "export/2" do
    test "exports the event setup" do
      spec = complex_event_fixture() |> export_json!()

      assert %{
               "version" => 1,
               "event" => event,
               "forms" => forms,
               "promo_codes" => promo_codes,
               "batches" => batches
             } = spec

      assert %{
               "name" => "Reception party",
               "image_url" => "https://example.com/party.png",
               "is_hidden" => true,
               "max_order_size" => 2,
               "default_form" => "default"
             } = event

      assert Map.keys(forms) == ["default", "food-form"]

      assert promo_codes == %{
               "group-1" => %{"code" => "GROUP1", "name" => "Group 1"},
               "unused" => %{"code" => "UNUSED", "name" => nil}
             }

      assert [
               %{
                 "name" => "Groups",
                 "max_size" => 144,
                 "ticket_types" => [],
                 "releases" => [release],
                 "sub_batches" => [
                   %{"name" => "Group 1", "sub_batches" => [], "ticket_types" => [ticket_type]}
                 ]
               },
               %{"name" => "External", "sub_batches" => []}
             ] = batches

      assert %{
               "name" => "Ticket (alcohol)",
               "price" => 150,
               "restricted" => true,
               "promo_codes" => ["group-1"],
               "purchase_limit" => 1,
               "purchasable" => true,
               "form" => "food-form",
               "start_time" => nil
             } = ticket_type

      assert release == %{
               "name" => "Main release",
               "name_sv" => "Släpp",
               "opens_at" => "2026-08-20T12:00:00+02:00",
               "signup_window_minutes" => 60,
               "purchase_window_minutes" => 30,
               "max_tickets_per_order" => 1
             }
    end

    test "writes times with the Stockholm offset" do
      %{"event" => event, "batches" => [groups | _]} = complex_event_fixture() |> export_json!()

      assert event["start_time"] == "2026-08-28T18:00:00+02:00"
      assert event["end_time"] == "2026-08-29T01:00:00+02:00"

      [%{"ticket_types" => [ticket_type]}] = groups["sub_batches"]
      assert ticket_type["release_time"] == "2026-11-20T18:00:00+01:00"
    end

    test "leaves out archived and legacy questions and archived options" do
      %{"forms" => %{"food-form" => form}} = complex_event_fixture() |> export_json!()

      assert %{
               "name" => "Food form",
               "description" => "Food",
               "description_sv" => "Mat",
               "questions" => [question]
             } = form

      assert question == %{
               "type" => "select",
               "name" => "Food preference",
               "name_sv" => "Matpreferens",
               "description" => nil,
               "description_sv" => nil,
               "required" => true,
               "allow_other" => true,
               "sensitive" => false,
               "purpose" => nil,
               "purpose_sv" => nil,
               "options" => [%{"label" => "Vegetarian", "label_sv" => "Vegetarisk"}]
             }
    end

    test "contains no database ids, sales or draw state" do
      json = complex_event_fixture() |> export_json!() |> Jason.encode!()

      for key <- ~w(id event_id team_id form_id ticket_batch_id parent_batch_id seed drawn_at
                    inserted_at updated_at archived_at position tickets orders signups) do
        refute json =~ ~s("#{key}":), "spec contains #{key}"
      end
    end

    test "disambiguates forms with the same name" do
      event = event_fixture()
      scope = manager_scope(event)

      for _ <- 1..2 do
        {:ok, _} =
          Tiki.Forms.create_form(scope, event, %{name: "Extra", description: "d"})
      end

      assert %{"forms" => forms} = export_json!(event)
      assert Map.keys(forms) == ["default", "extra", "extra-2"]
    end

    test "leaves out refs to forms of other events" do
      event = event_fixture()
      other = event_fixture()
      # Inserted directly: the context functions don't allow it.
      batch = Repo.insert!(%Tiki.Tickets.TicketBatch{name: "B", event_id: event.id})

      Repo.insert!(%Tiki.Tickets.TicketType{
        name: "T",
        price: 0,
        ticket_batch_id: batch.id,
        form_id: other.default_form_id
      })

      assert %{"batches" => [%{"ticket_types" => [%{"form" => nil}]}]} = export_json!(event)
    end

    test "requires :event_view" do
      event = event_fixture()
      other = event_fixture()

      assert {:error, :unauthorized} = EventSpecs.export(manager_scope(other), event)
    end

    test "auditors export any event" do
      event = event_fixture()

      auditor =
        Tiki.AccountsFixtures.user_fixture() |> Tiki.AccountsFixtures.grant_permission("audit")

      assert {:ok, _spec} = EventSpecs.export(Tiki.Accounts.Scope.for_user(auditor), event)
    end
  end

  test "filename/1" do
    assert EventSpecs.filename(%Tiki.Events.Event{name: "Mottagningsfest 2026!"}) ==
             "mottagningsfest-2026.tiki.json"

    assert EventSpecs.filename(%Tiki.Events.Event{name: "Sångarafton"}) ==
             "sangarafton.tiki.json"
  end
end
