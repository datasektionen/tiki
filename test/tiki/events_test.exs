defmodule Tiki.EventsTest do
  use Tiki.DataCase

  alias Tiki.Events

  describe "event lists" do
    import Tiki.EventsFixtures

    alias Tiki.Accounts.Scope

    defp ids(%Tiki.Repo.Page{entries: entries}), do: ids(entries)
    defp ids(events), do: Enum.map(events, & &1.id)

    defp in_days(days), do: DateTime.add(DateTime.utc_now(), days, :day)

    setup do
      membership = Tiki.TeamsFixtures.membership_fixture()
      user = Tiki.Repo.get!(Tiki.Accounts.User, membership.user_id)
      team = Tiki.Repo.get!(Tiki.Teams.Team, membership.team_id)

      %{team: team, scope: Scope.for_user(user) |> Scope.put_team(team)}
    end

    test "list_team_events/3 lists the team's events, newest first", ctx do
      old = event_fixture(%{team_id: ctx.team.id, start_time: in_days(-30)})
      new = event_fixture(%{team_id: ctx.team.id, start_time: in_days(30)})
      _other_team = event_fixture()

      assert ids(Events.list_team_events(ctx.scope)) == [new.id, old.id]
    end

    test "list_team_events/3 is empty without a team or a membership", ctx do
      event_fixture(%{team_id: ctx.team.id})
      outsider = Scope.for_user(Tiki.AccountsFixtures.user_fixture())

      assert ids(Events.list_team_events(%{ctx.scope | team: nil})) == []
      assert ids(Events.list_team_events(Scope.put_team(outsider, ctx.team))) == []
    end

    test "list_events/3 lists every event for site admins only", ctx do
      event = event_fixture()
      admin = Scope.for_user(Tiki.AccountsFixtures.admin_user_fixture())

      assert event.id in ids(Events.list_events(admin))
      assert ids(Events.list_events(ctx.scope)) == []
    end

    test "searches by English or Swedish name", ctx do
      gasque = event_fixture(%{team_id: ctx.team.id, name: "Spring Gasque", name_sv: "Vårgasque"})
      _other = event_fixture(%{team_id: ctx.team.id, name: "Pub", name_sv: "Pub"})

      assert ids(Events.list_team_events(ctx.scope, %{"q" => "gasq"})) == [gasque.id]
      assert ids(Events.list_team_events(ctx.scope, %{"q" => "vårg"})) == [gasque.id]
      assert ids(Events.list_team_events(ctx.scope, %{"q" => "%"})) == []
    end

    test "list_public_events/1 filters by date and leaves out hidden events" do
      soon = event_fixture(%{start_time: in_days(7)})
      later = event_fixture(%{start_time: in_days(14)})
      past = event_fixture(%{start_time: in_days(-7)})
      _hidden = event_fixture(%{start_time: in_days(7), is_hidden: true})

      assert ids(Events.list_public_events(%{"date" => "upcoming", "sort" => "date"})) ==
               [soon.id, later.id]

      assert ids(Events.list_public_events(%{"date" => "past"})) == [past.id]
    end

    test "list_public_events/1 sorts by paid orders" do
      quiet = event_fixture(%{start_time: in_days(7)})
      popular = event_fixture(%{start_time: in_days(14)})

      for _ <- 1..2,
          do: Tiki.OrdersFixtures.order_fixture(%{status: :paid}, event: popular)

      assert ids(Events.list_public_events(%{"date" => "upcoming", "sort" => "-popularity"})) ==
               [popular.id, quiet.id]
    end
  end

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

    defp team_scope(team_id, role) do
      user = Tiki.AccountsFixtures.user_fixture()
      Tiki.Repo.insert!(%Tiki.Teams.Membership{user_id: user.id, team_id: team_id, role: role})
      Tiki.Accounts.Scope.for(user: user.id, team: team_id)
    end

    defp event_attrs(attrs \\ %{}) do
      Enum.into(attrs, %{
        description: "some description",
        description_sv: "någon beskrivning",
        start_time: ~U[2023-03-25 16:55:00Z],
        name: "some name",
        name_sv: "något namn"
      })
    end

    test "create_event/2 with valid data creates a event" do
      team = Tiki.TeamsFixtures.team_fixture()
      scope = team_scope(team.id, :admin)

      assert {:ok, %Event{} = event} = Events.create_event(scope, event_attrs())
      assert event.team_id == team.id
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

    test "create_event/2 uses the scope's team, not team_id in attrs" do
      team = Tiki.TeamsFixtures.team_fixture()
      other = Tiki.TeamsFixtures.team_fixture()
      scope = team_scope(team.id, :admin)

      assert {:ok, event} = Events.create_event(scope, event_attrs(%{team_id: other.id}))
      assert event.team_id == team.id

      params = %{"name" => "n", "name_sv" => "n", "description" => "d", "description_sv" => "d"}
      params = Map.merge(params, %{"start_time" => "2023-03-25T16:55:00Z", "team_id" => other.id})
      assert {:ok, event} = Events.create_event(scope, params)
      assert event.team_id == team.id
    end

    test "create_event/2 refuses team members, outsiders, auditors and a scope without team" do
      team = Tiki.TeamsFixtures.team_fixture()
      outsider = team_scope(Tiki.TeamsFixtures.team_fixture().id, :admin)

      auditor =
        Tiki.AccountsFixtures.user_fixture() |> Tiki.AccountsFixtures.grant_permission("audit")

      for scope <- [
            team_scope(team.id, :member),
            %{outsider | team: Tiki.Teams.get_team!(team.id)},
            Tiki.Accounts.Scope.for(user: auditor.id, team: team.id),
            %{team_scope(team.id, :admin) | team: nil}
          ] do
        assert {:error, :unauthorized} = Events.create_event(scope, event_attrs())
      end

      refute Tiki.Repo.exists?(from e in Event, where: e.team_id == ^team.id)
    end

    test "create_event/2 with invalid data returns error changeset" do
      scope = team_scope(Tiki.TeamsFixtures.team_fixture().id, :admin)
      assert {:error, %Ecto.Changeset{}} = Events.create_event(scope, @invalid_attrs)
    end

    test "update_event/3 with valid data updates the event" do
      event = event_fixture()

      update_attrs = %{
        description: "some updated description",
        description_sv: "någon uppdaterad beskrivning",
        name: "some updated name",
        name_sv: "något uppdaterat namn",
        start_time: ~U[2023-03-26 16:55:00Z]
      }

      scope = team_scope(event.team_id, :member)
      assert {:ok, %Event{} = event} = Events.update_event(scope, event, update_attrs)
      assert event.description == "some updated description"
      assert event.description_sv == "någon uppdaterad beskrivning"
      assert event.start_time == ~U[2023-03-26 16:55:00Z]
      assert event.name == "some updated name"
      assert event.name_sv == "något uppdaterat namn"
    end

    test "update_event/3 with invalid data returns error changeset" do
      event = event_fixture() |> Tiki.Repo.preload([:team])
      scope = team_scope(event.team_id, :admin)
      assert {:error, %Ecto.Changeset{}} = Events.update_event(scope, event, @invalid_attrs)
      assert event == Events.get_event!(event.id)
    end

    test "update_event/3 and delete_event/2 refuse other teams and auditors" do
      event = event_fixture()
      other_team = Tiki.TeamsFixtures.team_fixture()

      auditor =
        Tiki.AccountsFixtures.user_fixture() |> Tiki.AccountsFixtures.grant_permission("audit")

      # The selected team is not a permission: an admin of another team is
      # refused even with the event's team selected.
      outsider = %{team_scope(other_team.id, :admin) | team: Tiki.Teams.get_team!(event.team_id)}

      for scope <- [outsider, Tiki.Accounts.Scope.for(user: auditor.id, team: event.team_id)] do
        assert {:error, :unauthorized} = Events.update_event(scope, event, %{name: "changed"})
        assert {:error, :unauthorized} = Events.delete_event(scope, event)
      end

      assert Events.get_event!(event.id).name == event.name
    end

    test "delete_event/2 deletes the event" do
      event = event_fixture()
      assert {:ok, %Event{}} = Events.delete_event(team_scope(event.team_id, :member), event)
      assert_raise Ecto.NoResultsError, fn -> Events.get_event!(event.id) end
    end

    test "delete_event/2 deletes batches, ticket types and forms with the event" do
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

      assert {:ok, %Event{}} = Events.delete_event(scope, event)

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
