defmodule Tiki.TicketsTest do
  use Tiki.DataCase

  alias Tiki.Tickets
  alias Tiki.Accounts.Scope

  # A Hive admin, who may manage every event.
  defp admin_scope(nil), do: Scope.for(user: Tiki.AccountsFixtures.admin_user_fixture().id)

  defp admin_scope(event_id),
    do: Scope.for(event: event_id, user: Tiki.AccountsFixtures.admin_user_fixture().id)

  describe "ticket_batch" do
    alias Tiki.Tickets.TicketBatch

    import Tiki.TicketsFixtures

    @invalid_attrs %{max_size: nil, name: nil}

    test "list_ticket_batch/0 returns all ticket_batch" do
      ticket_batch = ticket_batch_fixture()
      assert Tickets.list_ticket_batches() == [ticket_batch]
    end

    test "get_ticket_batch!/1 returns the ticket_batch with given id" do
      ticket_batch = ticket_batch_fixture()
      assert Tickets.get_ticket_batch!(ticket_batch.id) == ticket_batch
    end

    test "create_ticket_batch/1 with valid data creates a ticket_batch" do
      event = Tiki.EventsFixtures.event_fixture()
      valid_attrs = %{max_size: 42, name: "some name"}

      assert {:ok, %TicketBatch{} = ticket_batch} =
               Tickets.create_ticket_batch(admin_scope(event.id), valid_attrs)

      assert ticket_batch.max_size == 42
      assert ticket_batch.name == "some name"
    end

    test "create_ticket_batch/1 with invalid data returns error changeset" do
      event = Tiki.EventsFixtures.event_fixture()
      scope = admin_scope(event.id)

      assert {:error, %Ecto.Changeset{}} =
               Tickets.create_ticket_batch(scope, @invalid_attrs)
    end

    test "update_ticket_batch/2 with valid data updates the ticket_batch" do
      ticket_batch = ticket_batch_fixture()
      update_attrs = %{max_size: 43, name: "some updated name"}
      scope = admin_scope(ticket_batch.event_id)

      assert {:ok, %TicketBatch{} = ticket_batch} =
               Tickets.update_ticket_batch(scope, ticket_batch, update_attrs)

      assert ticket_batch.max_size == 43
      assert ticket_batch.name == "some updated name"
    end

    test "update_ticket_batch/2 with invalid data returns error changeset" do
      ticket_batch = ticket_batch_fixture()

      scope = admin_scope(ticket_batch.event_id)

      assert {:error, %Ecto.Changeset{}} =
               Tickets.update_ticket_batch(scope, ticket_batch, @invalid_attrs)

      assert ticket_batch == Tickets.get_ticket_batch!(ticket_batch.id)

      assert {:error, %Ecto.Changeset{}} =
               Tickets.update_ticket_batch(scope, ticket_batch, %{
                 :parent_batch_id => ticket_batch.id
               })
    end

    test "a parent batch must belong to the same event" do
      batch = ticket_batch_fixture()
      other = ticket_batch_fixture()
      scope = admin_scope(batch.event_id)

      assert {:error, changeset} =
               Tickets.create_ticket_batch(scope, %{
                 name: "x",
                 max_size: 1,
                 parent_batch_id: other.id
               })

      assert %{parent_batch_id: [_]} = errors_on(changeset)

      assert {:error, changeset} =
               Tickets.update_ticket_batch(scope, batch, %{parent_batch_id: other.id})

      assert %{parent_batch_id: [_]} = errors_on(changeset)
      assert Tickets.get_ticket_batch!(batch.id).parent_batch_id == nil
    end

    test "update_ticket_batch/2 rejects a two-batch cycle" do
      event = Tiki.EventsFixtures.event_fixture()
      scope = admin_scope(event.id)
      {:ok, batch_a} = Tickets.create_ticket_batch(scope, %{name: "A", max_size: 10})

      {:ok, batch_b} =
        Tickets.create_ticket_batch(scope, %{name: "B", max_size: 10, parent_batch_id: batch_a.id})

      assert {:error, %Ecto.Changeset{errors: [parent_batch_id: {"would create a cycle", []}]}} =
               Tickets.update_ticket_batch(admin_scope(event.id), batch_a, %{
                 parent_batch_id: batch_b.id
               })
    end

    test "update_ticket_batch/2 rejects a longer cycle" do
      event = Tiki.EventsFixtures.event_fixture()
      scope = admin_scope(event.id)
      {:ok, batch_a} = Tickets.create_ticket_batch(scope, %{name: "A", max_size: 10})

      {:ok, batch_b} =
        Tickets.create_ticket_batch(scope, %{name: "B", max_size: 10, parent_batch_id: batch_a.id})

      {:ok, batch_c} =
        Tickets.create_ticket_batch(scope, %{name: "C", max_size: 10, parent_batch_id: batch_b.id})

      assert {:error, %Ecto.Changeset{errors: [parent_batch_id: {"would create a cycle", []}]}} =
               Tickets.update_ticket_batch(admin_scope(event.id), batch_a, %{
                 parent_batch_id: batch_c.id
               })
    end

    test "delete_ticket_batch/1 deletes the ticket_batch" do
      ticket_batch = ticket_batch_fixture()

      assert {:ok, %TicketBatch{}} =
               Tickets.delete_ticket_batch(admin_scope(ticket_batch.event_id), ticket_batch)

      assert_raise Ecto.NoResultsError, fn -> Tickets.get_ticket_batch!(ticket_batch.id) end
    end

    test "change_ticket_batch/1 returns a ticket_batch changeset" do
      ticket_batch = ticket_batch_fixture()
      assert %Ecto.Changeset{} = Tickets.change_ticket_batch(ticket_batch)
    end
  end

  test "list_batch_tree/1 nests sub-batches under their batch, by name" do
    event = Tiki.EventsFixtures.event_fixture()
    scope = Scope.for(event: event.id, user: Tiki.AccountsFixtures.admin_user_fixture().id)

    {:ok, b} = Tickets.create_ticket_batch(scope, %{name: "B", max_size: 10})
    {:ok, a} = Tickets.create_ticket_batch(scope, %{name: "A", max_size: 10})

    {:ok, child} =
      Tickets.create_ticket_batch(scope, %{name: "C", max_size: 10, parent_batch_id: a.id})

    assert [
             %{batch: %{id: a_id}, children: [%{batch: %{id: child_id}, children: []}]},
             %{batch: %{id: b_id}, children: []}
           ] = Tickets.list_batch_tree(event.id)

    assert {a_id, child_id, b_id} == {a.id, child.id, b.id}
  end

  describe "ticket_types" do
    alias Tiki.Tickets.TicketType

    import Tiki.TicketsFixtures

    @invalid_attrs %{
      description: nil,
      expire_time: nil,
      name: nil,
      price: nil,
      purchasable: nil,
      release_time: nil
    }

    test "list_ticket_type/0 returns all ticket_types" do
      ticket_types = ticket_type_fixture()
      assert Tickets.list_ticket_types() == [ticket_types]
    end

    test "get_ticket_type!/1 returns the ticket_types with given id" do
      ticket_types = ticket_type_fixture() |> Repo.preload(:ticket_batch)
      assert Tickets.get_ticket_type!(ticket_types.id) == ticket_types
    end

    test "create_ticket_type/1 with valid data creates a ticket_types" do
      batch = ticket_batch_fixture()
      event = Tiki.Events.get_event!(batch.event_id)

      {:ok, form} =
        Tiki.Forms.create_form(Tiki.FormsFixtures.manager_scope(event), event, %{
          name: "f",
          description: "d"
        })

      Tiki.Orders.subscribe(batch.event_id)

      valid_attrs = %{
        description: "some description",
        description_sv: "någon beskrivning",
        expire_time: ~U[2023-03-25 18:01:00Z],
        name: "some name",
        name_sv: "något namn",
        price: 42,
        purchasable: true,
        release_time: ~U[2023-03-25 18:01:00Z],
        ticket_batch_id: batch.id,
        form_id: form.id
      }

      scope =
        Scope.for(event: batch.event_id, user: Tiki.AccountsFixtures.admin_user_fixture().id)

      assert {:ok, %TicketType{} = ticket_types} =
               Tickets.create_ticket_type(scope, valid_attrs)

      assert ticket_types.description == "some description"
      assert ticket_types.expire_time == ~U[2023-03-25 18:01:00Z]
      assert ticket_types.name == "some name"
      assert ticket_types.price == 42
      assert ticket_types.purchasable == true
      assert ticket_types.release_time == ~U[2023-03-25 18:01:00Z]

      assert_received {:tickets_updated, _ticket_types}
    end

    test "create_ticket_type/1 with invalid data returns error changeset" do
      scope = %Scope{
        event: Tiki.EventsFixtures.event_fixture(),
        user: Tiki.AccountsFixtures.admin_user_fixture()
      }

      assert {:error, %Ecto.Changeset{}} = Tickets.create_ticket_type(scope, @invalid_attrs)
    end

    test "a ticket type's form must belong to its event" do
      batch = ticket_batch_fixture()
      ticket_type = ticket_type_fixture(%{ticket_batch_id: batch.id})
      other_form = Tiki.FormsFixtures.form_fixture()

      scope = %Scope{
        event: Tiki.Events.get_event!(batch.event_id),
        user: Tiki.AccountsFixtures.admin_user_fixture()
      }

      assert {:error, changeset} =
               Tickets.create_ticket_type(scope, %{
                 name: "x",
                 name_sv: "x",
                 price: 1,
                 ticket_batch_id: batch.id,
                 form_id: other_form.id
               })

      assert %{form_id: [_]} = errors_on(changeset)

      assert {:error, changeset} =
               Tickets.update_ticket_type(scope, ticket_type, %{form_id: other_form.id})

      assert %{form_id: [_]} = errors_on(changeset)
      assert Tickets.get_ticket_type!(ticket_type.id).form_id == ticket_type.form_id
    end

    test "create_ticket_type/1 with unauthorized user returns error changeset" do
      scope = %Scope{
        event: Tiki.EventsFixtures.event_fixture(),
        user: Tiki.AccountsFixtures.user_fixture()
      }

      assert {:error, :unauthorized} = Tickets.create_ticket_type(scope, @invalid_attrs)
    end

    test "update_ticket_type/2 with valid data updates the ticket_types" do
      batch = ticket_batch_fixture()
      ticket_types = ticket_type_fixture(%{ticket_batch_id: batch.id})
      Tiki.Orders.subscribe(batch.event_id)

      update_attrs = %{
        description: "some updated description",
        description_sv: "någon uppdaterad beskrivning",
        expire_time: ~U[2023-03-26 18:01:00Z],
        name: "some updated name",
        name_sv: "något uppdaterat namn",
        price: 43,
        purchasable: false,
        release_time: ~U[2023-03-26 18:01:00Z]
      }

      assert {:ok, %TicketType{} = ticket_types} =
               Tickets.update_ticket_type(
                 admin_scope(batch.event_id),
                 ticket_types,
                 update_attrs
               )

      assert ticket_types.description == "some updated description"
      assert ticket_types.expire_time == ~U[2023-03-26 18:01:00Z]
      assert ticket_types.name == "some updated name"
      assert ticket_types.price == 43
      assert ticket_types.purchasable == false
      assert ticket_types.release_time == ~U[2023-03-26 18:01:00Z]

      assert_received {:tickets_updated, _ticket_types}
    end

    test "update_ticket_type/2 with invalid data returns error changeset" do
      ticket_type = ticket_type_fixture() |> Repo.preload(:ticket_batch)

      scope = admin_scope(ticket_type.ticket_batch.event_id)

      assert {:error, %Ecto.Changeset{}} =
               Tickets.update_ticket_type(
                 scope,
                 ticket_type,
                 @invalid_attrs
               )

      assert ticket_type == Tickets.get_ticket_type!(ticket_type.id)
    end

    test "batch and ticket type writes need event_manage on their own event" do
      batch = ticket_batch_fixture()
      ticket_type = ticket_type_fixture(%{ticket_batch_id: batch.id})
      event = Tiki.Events.get_event!(batch.event_id)
      other_manager = Tiki.FormsFixtures.manager_scope(Tiki.EventsFixtures.event_fixture())
      scope = Scope.put_event(other_manager, event)

      assert {:error, :unauthorized} =
               Tickets.create_ticket_batch(scope, %{name: "x", max_size: 1})

      assert {:error, :unauthorized} = Tickets.update_ticket_batch(scope, batch, %{name: "x"})

      assert {:error, :unauthorized} =
               Tickets.update_ticket_type(scope, ticket_type, %{name: "x"})

      assert {:error, :unauthorized} = Tickets.delete_ticket_type(scope, ticket_type)
      assert {:error, :unauthorized} = Tickets.delete_ticket_batch(scope, batch)

      assert Tickets.get_ticket_batch!(batch.id).name == batch.name
      assert Tickets.get_ticket_type!(ticket_type.id).name == ticket_type.name
    end

    test "delete_ticket_type/1 deletes the ticket_types" do
      batch = ticket_batch_fixture()
      ticket_types = ticket_type_fixture(%{ticket_batch_id: batch.id})
      Tiki.Orders.subscribe(batch.event_id)

      assert {:ok, %TicketType{}} = Tickets.delete_ticket_type(admin_scope(nil), ticket_types)
      assert_raise Ecto.NoResultsError, fn -> Tickets.get_ticket_type!(ticket_types.id) end
      assert_received {:tickets_updated, _ticket_types}
    end

    test "change_ticket_type/1 returns a ticket_types changeset" do
      ticket_types = ticket_type_fixture()
      assert %Ecto.Changeset{} = Tickets.change_ticket_type(ticket_types)
    end
  end
end
