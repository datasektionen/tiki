defmodule Tiki.EventsFixtures do
  @moduledoc """
  This module defines test helpers for creating
  entities via the `Tiki.Events` context.
  """

  @doc """
  Generate a event.
  """
  def event_fixture(attrs \\ %{}) do
    attrs = Map.new(attrs)
    team_id = Map.get_lazy(attrs, :team_id, fn -> Tiki.TeamsFixtures.team_fixture().id end)

    admin =
      Tiki.AccountsFixtures.unconfirmed_user_fixture()
      |> Tiki.AccountsFixtures.grant_permission("admin")

    scope = Tiki.Accounts.Scope.for(team: team_id, user: admin.id)

    {:ok, event} =
      attrs
      |> Enum.into(%{
        description: "some description",
        description_sv: "någon beskrivning",
        start_time: future_start_time(),
        name: "some name",
        name_sv: "något namn",
        location: "some location",
        is_hidden: false
      })
      |> then(&Tiki.Events.create_event(scope, &1))

    event
  end

  # In the future, so the event hasn't ended and its form answers aren't anonymised.
  defp future_start_time do
    DateTime.utc_now(:second)
    |> DateTime.add(60, :day)
    |> DateTime.shift_zone!("Europe/Stockholm")
  end

  @doc """
  Generate an example event, with batches and ticket types.
  """
  def example_event_fixture(attrs \\ %{}) do
    event = event_fixture(attrs)

    user =
      Tiki.AccountsFixtures.user_fixture()
      |> Tiki.AccountsFixtures.grant_permission("admin")

    scope = Tiki.Accounts.Scope.for(event: event.id, user: user.id)

    {:ok, external} =
      Tiki.Tickets.create_ticket_batch(scope, %{
        name: "External",
        max_size: 5
      })

    {:ok, regular} =
      Tiki.Tickets.create_ticket_batch(scope, %{
        name: "Biljetter",
        max_size: 20
      })

    {:ok, alumns} =
      Tiki.Tickets.create_ticket_batch(scope, %{
        name: "Alumner",
        parent_batch_id: regular.id
      })

    {:ok, students} =
      Tiki.Tickets.create_ticket_batch(scope, %{
        name: "Studenter",
        parent_batch_id: regular.id
      })

    Tiki.Tickets.create_ticket_type(scope, %{
      ticket_batch_id: external.id,
      name: "Styrelser",
      name_sv: "Styrelser",
      description: "External ticket for board members",
      description_sv: "Extern biljett för styrelser",
      price: 600
    })

    Tiki.Tickets.create_ticket_type(scope, %{
      ticket_batch_id: external.id,
      name: "Inbjudna",
      name_sv: "Inbjudna",
      description: "External ticket for invited guests",
      description_sv: "Extern biljett för inbjudna gäster",
      price: 600
    })

    Tiki.Tickets.create_ticket_type(scope, %{
      ticket_batch_id: students.id,
      name: "Studentbiljett",
      name_sv: "Studentbiljett",
      description: "Student ticket",
      description_sv: "Biljett för studenter",
      price: 400
    })

    Tiki.Tickets.create_ticket_type(scope, %{
      ticket_batch_id: alumns.id,
      name: "Alumnbiljett",
      name_sv: "Alumnbiljett",
      description: "Alumni ticket",
      description_sv: "Biljett för alumner",
      price: 600
    })

    event
  end
end
