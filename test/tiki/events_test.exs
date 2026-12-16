defmodule Tiki.EventsTest do
  use Tiki.DataCase

  alias Tiki.Events

  describe "events" do
    alias Tiki.Events.Event

    import Tiki.EventsFixtures

    @invalid_attrs %{
      description: nil,
      description_sv: nil,
      start_time: nil,
      name: nil,
      name_sv: nil
    }

    test "list_events/0 returns all events" do
      event = event_fixture()
      assert Events.list_events() == [event]
    end

    test "list_public_events/0 returns all public events" do
      public_event = event_fixture(%{is_hidden: false})
      _private_event = event_fixture(%{is_hidden: true})

      assert Events.list_public_events() == [public_event]
    end

    test "list_team_events/1 returns all events for a team" do
      team = Tiki.TeamsFixtures.team_fixture()
      event = event_fixture(%{team_id: team.id})
      assert Events.list_team_events(team.id) == [event]
    end

    test "list_team_events/1 lists the most recent events first" do
      team = Tiki.TeamsFixtures.team_fixture()

      old =
        event_fixture(%{team_id: team.id, name: "A old", start_time: ~U[2024-01-01 18:00:00Z]})

      new =
        event_fixture(%{team_id: team.id, name: "B new", start_time: ~U[2026-01-01 18:00:00Z]})

      assert Enum.map(Events.list_team_events(team.id), & &1.id) == [new.id, old.id]
    end

    test "get_event!/1 returns the event with given id" do
      event = event_fixture() |> Tiki.Repo.preload([:team])
      assert Events.get_event!(event.id) == event
    end

    test "get_event!/1 can preload tickt types" do
      event = event_fixture() |> Tiki.Repo.preload(ticket_batches: [:ticket_types], team: [])
      assert Events.get_event!(event.id, preload_ticket_types: true) == event
    end

    test "get_event_ticket_types/1 returns a list of ticket types for an event" do
      event = event_fixture()
      assert Events.get_event_ticket_types(event.id) == []

      ticket_types =
        Enum.flat_map(1..3, fn _ ->
          batch = Tiki.TicketsFixtures.ticket_batch_fixture(%{event: event})

          Enum.map(1..3, fn _ ->
            Tiki.TicketsFixtures.ticket_type_fixture(%{ticket_batch_id: batch.id})
          end)
        end)

      assert Events.get_event_ticket_types(event.id) |> Enum.sort() == ticket_types |> Enum.sort()
    end

    test "create_event/1 with valid data creates a event" do
      team = Tiki.TeamsFixtures.team_fixture()

      valid_attrs = %{
        description: "some description",
        description_sv: "någon beskrivning",
        start_time: ~U[2023-03-25 16:55:00Z],
        name: "some name",
        name_sv: "något namn",
        team_id: team.id
      }

      assert {:ok, %Event{} = event} = Events.create_event(valid_attrs)
      assert event.description == "some description"
      assert event.start_time == ~U[2023-03-25 16:55:00Z]
      assert event.name == "some name"
      assert event.name_sv == "något namn"
      assert event.description_sv == "någon beskrivning"
      assert event.is_hidden

      # Assert that we have a default form

      assert event.default_form_id != nil

      form = Tiki.Forms.get_form!(event.default_form_id)

      assert form.event_id == event.id
      assert form.name =~ "Default form"
      assert form.description =~ "We need some information to organize our event"

      assert form.questions == []
    end

    test "create_event/1 with invalid data returns error changeset" do
      assert {:error, %Ecto.Changeset{}} = Events.create_event(@invalid_attrs)
    end

    test "update_event/2 with valid data updates the event" do
      event = event_fixture()

      update_attrs = %{
        description: "some updated description",
        description_sv: "någon uppdaterad beskrivning",
        name: "some updated name",
        name_sv: "något uppdaterat namn",
        start_time: ~U[2023-03-26 16:55:00Z]
      }

      assert {:ok, %Event{} = event} = Events.update_event(event, update_attrs)
      assert event.description == "some updated description"
      assert event.description_sv == "någon uppdaterad beskrivning"
      assert event.start_time == ~U[2023-03-26 16:55:00Z]
      assert event.name == "some updated name"
      assert event.name_sv == "något uppdaterat namn"
    end

    test "update_event/2 with invalid data returns error changeset" do
      event = event_fixture() |> Tiki.Repo.preload([:team])
      assert {:error, %Ecto.Changeset{}} = Events.update_event(event, @invalid_attrs)
      assert event == Events.get_event!(event.id)
    end

    test "delete_event/1 deletes the event" do
      event = event_fixture()
      assert {:ok, %Event{}} = Events.delete_event(event)
      assert_raise Ecto.NoResultsError, fn -> Events.get_event!(event.id) end
    end

    test "delete_event/1 deletes batches, ticket types and forms with the event" do
      event = event_fixture()
      batch = Tiki.TicketsFixtures.ticket_batch_fixture(%{event: event})

      sub_batch =
        Tiki.TicketsFixtures.ticket_batch_fixture(%{event: event, parent_batch_id: batch.id})

      scope = Tiki.FormsFixtures.manager_scope(event)

      {:ok, form} =
        Tiki.Forms.create_form(scope, event, %{name: "Extra form", description: "Extra"})

      ticket_type =
        Tiki.TicketsFixtures.ticket_type_fixture(%{
          ticket_batch_id: sub_batch.id,
          form_id: form.id
        })

      assert {:ok, %Event{}} = Events.delete_event(event)

      refute Tiki.Repo.get(Event, event.id)
      refute Tiki.Repo.get(Tiki.Tickets.TicketBatch, batch.id)
      refute Tiki.Repo.get(Tiki.Tickets.TicketBatch, sub_batch.id)
      refute Tiki.Repo.get(Tiki.Tickets.TicketType, ticket_type.id)
      refute Tiki.Repo.get(Tiki.Forms.Form, form.id)
    end

    test "change_event/1 returns a event changeset" do
      event = event_fixture()
      assert %Ecto.Changeset{} = Events.change_event(event)
    end
  end
end
