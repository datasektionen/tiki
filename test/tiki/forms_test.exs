defmodule Tiki.FormsTest do
  use Tiki.DataCase
  import Ecto.Query
  import Tiki.FormsFixtures

  describe "form" do
    defp text_q(name, opts \\ []),
      do: Map.merge(%{name: name, name_sv: name, type: "text"}, Map.new(opts))

    defp select_q(name, opts \\ []),
      do:
        Map.merge(
          %{
            name: name,
            name_sv: name,
            type: "select",
            options: [
              %{label: "Yes", label_sv: "Ja"},
              %{label: "No", label_sv: "Nej"}
            ]
          },
          Map.new(opts)
        )

    defp multi_q(name, opts), do: select_q(name, Map.new([{:type, "multi_select"} | opts]))

    test "list_forms_for_event/1 returns all forms" do
      form = form_fixture()
      assert form in Tiki.Forms.list_forms_for_event(form.event_id)
    end

    test "create_form/3 with valid data creates a form" do
      event = Tiki.EventsFixtures.event_fixture()

      assert {:ok, %Tiki.Forms.Form{}} =
               Tiki.Forms.create_form(manager_scope(event), event, %{
                 description: "some description",
                 name: "some name"
               })
    end

    test "create_form/3 with questions creates a form with questions" do
      event = Tiki.EventsFixtures.event_fixture()

      attrs = %{
        description: "some description",
        name: "some name",
        questions: [
          %{
            name: "Quesiton name",
            name_sv: "Frågans namn",
            type: "text"
          }
        ]
      }

      assert {:ok, %Tiki.Forms.Form{questions: [%Tiki.Forms.Question{type: :text}]}} =
               Tiki.Forms.create_form(manager_scope(event), event, attrs)
    end

    test "create_form/3 with invalid data returns an invalid changeset" do
      event = Tiki.EventsFixtures.event_fixture()

      assert {:error, %Ecto.Changeset{valid?: false}} =
               Tiki.Forms.create_form(manager_scope(event), event, %{})
    end

    test "create_form/3 with a blank option label in one language returns an invalid changeset" do
      event = Tiki.EventsFixtures.event_fixture()

      attrs = %{
        description: "some description",
        name: "some name",
        questions: [
          %{
            name: "Quesiton name",
            name_sv: "Frågans namn",
            type: "select",
            options: [
              %{label: "option 1", label_sv: "alternativ 1"},
              %{label: "option 2", label_sv: ""}
            ]
          }
        ]
      }

      assert {:error, %Ecto.Changeset{valid?: false}} =
               Tiki.Forms.create_form(manager_scope(event), event, attrs)
    end

    test "update_form/3 with valid data updates the form" do
      form = form_fixture()

      assert {:ok, %Tiki.Forms.Form{} = form} =
               Tiki.Forms.update_form(manager_scope(form.event_id), form, %{name: "New name"})

      assert form.name == "New name"
    end

    test "delete_form/2 deletes the form" do
      form = form_fixture()

      assert {:ok, %Tiki.Forms.Form{}} =
               Tiki.Forms.delete_form(manager_scope(form.event_id), form)

      assert_raise Ecto.NoResultsError, fn -> Tiki.Forms.get_form!(form.id) end
    end

    test "change_form/1 returns a form changeset" do
      form = form_fixture()
      assert %Ecto.Changeset{} = Tiki.Forms.change_form(form)
    end

    test "change_response/3 pre-fills one answer per active question, in order" do
      {ticket, form} = ticket_with_form_fixture([text_q("a"), text_q("b"), text_q("gone")])
      archive_question!(List.last(form.questions))
      {form, response} = Tiki.Forms.form_and_response(ticket)

      changeset = Tiki.Forms.change_response(form, response)
      answers = Ecto.Changeset.get_field(changeset, :answers)

      assert Enum.map(answers, & &1.question_id) == Enum.map(form.questions, & &1.id)
      assert length(answers) == 2
    end

    test "save_response/2 stores answers, name and email" do
      {ticket, form} = ticket_with_form_fixture([text_q("a"), text_q("b")])
      [a, b] = form.questions

      assert {:ok, response} =
               Tiki.Forms.save_response(
                 ticket,
                 response_params(%{a.id => " one ", b.id => "two"})
               )

      assert response.attendee_name == "Test Attendee"
      assert response.attendee_email == "attendee@example.com"
      assert [%{values: ["one"]}, %{values: ["two"]}] = response.answers
    end

    test "name and email are required" do
      {ticket, _form} = ticket_with_form_fixture([])

      assert {:error, changeset} =
               Tiki.Forms.save_response(ticket, %{"attendee_name" => "", "attendee_email" => "x"})

      assert %{attendee_name: ["can't be blank"], attendee_email: [_]} = errors_on(changeset)
    end

    test "a required question left out of the params is still validated" do
      {ticket, form} = ticket_with_form_fixture([text_q("a", required: true)])

      assert {:error, changeset} = Tiki.Forms.save_response(ticket, response_params())
      assert [%{values: ["Can't be blank"]}] = errors_on(changeset).answers
      assert Tiki.Repo.aggregate(Tiki.Forms.Response, :count) == 0
      assert form
    end

    test "select answers are option ids and must be one of the options" do
      {ticket, form} = ticket_with_form_fixture([select_q("pick")])
      [question] = form.questions
      [yes, no] = question.options

      assert {:error, changeset} =
               Tiki.Forms.save_response(ticket, response_params(%{question.id => "nope"}))

      assert [%{values: ["Must be an available option"]}] = errors_on(changeset).answers

      assert {:error, _} =
               Tiki.Forms.save_response(
                 ticket,
                 response_params(%{question.id => [yes.id, no.id]})
               )

      assert {:ok, %{answers: [%{values: [id]}]}} =
               Tiki.Forms.save_response(ticket, response_params(%{question.id => yes.id}))

      assert id == yes.id
    end

    test "a required multi select needs at least one option" do
      {ticket, form} = ticket_with_form_fixture([multi_q("pick", required: true)])
      [question] = form.questions
      [a, b] = question.options

      assert {:error, _} =
               Tiki.Forms.save_response(ticket, response_params(%{question.id => [""]}))

      assert {:ok, %{answers: [%{values: values}]}} =
               Tiki.Forms.save_response(ticket, response_params(%{question.id => [a.id, b.id]}))

      assert values == [a.id, b.id]
    end

    test "an email question must contain an email" do
      {ticket, form} = ticket_with_form_fixture([text_q("mail", type: "email")])
      [question] = form.questions

      assert {:error, _} =
               Tiki.Forms.save_response(ticket, response_params(%{question.id => "nope"}))

      assert {:ok, _} =
               Tiki.Forms.save_response(ticket, response_params(%{question.id => "a@b.se"}))
    end

    test "an answer to an unknown question is rejected" do
      {ticket, _form} = ticket_with_form_fixture([text_q("a")])

      params =
        response_params(%{}, %{
          "answers" => %{"0" => %{"question_id" => "999999", "values" => ["x"]}}
        })

      assert {:error, _} = Tiki.Forms.save_response(ticket, params)
    end

    test "saving again updates the same response" do
      {ticket, form} = ticket_with_form_fixture([text_q("a")])
      [a] = form.questions

      {:ok, first} = Tiki.Forms.save_response(ticket, response_params(%{a.id => "one"}))
      {:ok, second} = Tiki.Forms.save_response(ticket, response_params(%{a.id => "two"}))

      assert first.id == second.id
      assert [%{values: ["two"]}] = second.answers
      assert Tiki.Repo.aggregate(Tiki.Forms.Response, :count) == 1
    end

    test "a response keeps the form it was answered on" do
      {ticket, form} = ticket_with_form_fixture([text_q("a")])
      [a] = form.questions
      {:ok, response} = Tiki.Forms.save_response(ticket, response_params(%{a.id => "one"}))

      other = form_fixture(%{questions: [text_q("other")]})

      ticket
      |> Tiki.Repo.preload(:ticket_type)
      |> Map.fetch!(:ticket_type)
      |> Ecto.Changeset.change(form_id: other.id)
      |> Tiki.Repo.update!()

      {used, _} = Tiki.Forms.form_and_response(ticket)
      assert used.id == response.form_id
      assert {:ok, _} = Tiki.Forms.save_response(ticket, response_params(%{a.id => "two"}))
    end

    test "changing a question's type after answering does not break display or summary" do
      {ticket, form} = ticket_with_form_fixture([text_q("a")])
      [a] = form.questions
      {:ok, response} = Tiki.Forms.save_response(ticket, response_params(%{a.id => "free text"}))

      Tiki.Repo.get!(Tiki.Forms.Question, a.id)
      |> Ecto.Changeset.change(
        type: :select,
        options: [%Tiki.Forms.Option{id: Ecto.UUID.generate(), label: "Yes", label_sv: "Ja"}]
      )
      |> Tiki.Repo.update!()

      response = Tiki.Repo.preload(response, [form: :questions], force: true)
      assert [%{values: ["free text"]}] = Tiki.Forms.answer_rows(response)
      assert %{} = Tiki.Forms.summarize(%{Tiki.Forms.get_form!(form.id) | responses: [response]})
    end

    test "the summary counts the same option together in both languages" do
      {ticket, form} = ticket_with_form_fixture([select_q("pick")])
      [question] = form.questions
      [yes, _no] = question.options

      {:ok, r1} = Tiki.Forms.save_response(ticket, response_params(%{question.id => yes.id}))

      localized = fn locale ->
        Gettext.with_locale(TikiWeb.Gettext, locale, fn ->
          form = Tiki.Forms.get_form!(form.id) |> Tiki.Localizer.localize()
          Tiki.Forms.summarize(%{form | responses: [r1, r1]})
        end)
      end

      assert %{question.id => [{"Yes", 2}]} == localized.("en")
      assert %{question.id => [{"Ja", 2}]} == localized.("sv")
    end

    test "unknown option ids are shown as they are" do
      {ticket, form} = ticket_with_form_fixture([select_q("pick")])
      [question] = form.questions

      answer = %Tiki.Forms.Answer{question_id: question.id, values: ["legacy text"]}
      assert Tiki.Forms.display_values(question, answer) == ["legacy text"]
      assert ticket
    end

    test "export quotes formulas and names the zip without spaces" do
      assert Tiki.Forms.csv_cell("=1+1") == "'=1+1"
      assert Tiki.Forms.csv_cell("@x") == "'@x"
      assert Tiki.Forms.csv_cell("hello") == "hello"

      {ticket, form} = ticket_with_form_fixture([text_q("a")])
      [a] = form.questions
      {:ok, _} = Tiki.Forms.save_response(ticket, response_params(%{a.id => "=1+1"}))
      event_id = Tiki.Forms.get_form!(form.id).event_id

      assert {:ok, {name, binary}} =
               Tiki.Forms.export_event_forms(
                 manager_scope(event_id),
                 Tiki.Events.get_event!(event_id)
               )

      refute List.to_string(name) =~ ~r/[\s:]/
      {:ok, files} = :zip.extract(binary, [:memory])
      assert Enum.any?(files, fn {_, csv} -> csv =~ "'=1+1" end)
    end
  end

  describe "structured options" do
    test "a select question without options is invalid" do
      event = Tiki.EventsFixtures.event_fixture()

      attrs = %{
        description: "d",
        name: "n",
        questions: [%{name: "Q", name_sv: "F", type: "select", options: []}]
      }

      assert {:error, %Ecto.Changeset{valid?: false}} =
               Tiki.Forms.create_form(manager_scope(event), event, attrs)
    end

    test "options get stable ids that survive an update" do
      event = Tiki.EventsFixtures.event_fixture()

      {:ok, form} =
        Tiki.Forms.create_form(manager_scope(event), event, %{
          description: "d",
          name: "n",
          questions: [
            %{
              name: "Q",
              name_sv: "F",
              type: "select",
              options: [%{label: "a", label_sv: "A"}, %{label: "b", label_sv: "B"}]
            }
          ]
        })

      [question] = Tiki.Forms.get_form!(form.id).questions
      [a, b] = question.options
      assert a.id && b.id && a.id != b.id

      {:ok, _} =
        Tiki.Forms.update_form(
          manager_scope(form.event_id),
          Tiki.Forms.get_active_form!(form.id),
          %{
            "questions" => %{
              "0" => %{
                "id" => question.id,
                "options" => %{
                  "0" => %{"id" => a.id, "label" => "a renamed", "label_sv" => "A"},
                  "1" => %{"id" => b.id, "label" => "b", "label_sv" => "B"}
                }
              }
            }
          }
        )

      [question] = Tiki.Forms.get_form!(form.id).questions
      assert [%{id: id1, label: "a renamed"}, %{id: id2}] = question.options
      assert {id1, id2} == {a.id, b.id}
    end
  end

  describe "form schema schema refactor" do
    defp q(name), do: %{name: name, name_sv: name, type: "text"}

    test "questions keep the order they were submitted in" do
      event = Tiki.EventsFixtures.event_fixture()

      {:ok, form} =
        Tiki.Forms.create_form(manager_scope(event), event, %{
          name: "n",
          description: "d",
          questions: [q("c"), q("a"), q("b")]
        })

      assert Enum.map(form.questions, & &1.position) == [0, 1, 2]
      assert Enum.map(Tiki.Forms.get_form!(form.id).questions, & &1.name) == ["c", "a", "b"]
    end

    test "update_form/3 reassigns positions from the new order" do
      event = Tiki.EventsFixtures.event_fixture()

      {:ok, form} =
        Tiki.Forms.create_form(manager_scope(event), event, %{
          name: "n",
          description: "d",
          questions: [q("a"), q("b"), q("c")]
        })

      [a, b, c] = form.questions

      {:ok, _} =
        Tiki.Forms.update_form(manager_scope(form.event_id), form, %{
          "questions" => %{
            "0" => %{"id" => a.id},
            "1" => %{"id" => b.id},
            "2" => %{"id" => c.id}
          },
          "questions_sort" => ["2", "0", "1"]
        })

      assert Enum.map(Tiki.Forms.get_form!(form.id).questions, & &1.name) == ["c", "a", "b"]
    end

    test "a ticket can only have one response" do
      response = response_fixture()

      assert {:error, changeset} =
               %Tiki.Forms.Response{form_id: response.form_id, ticket_id: response.ticket_id}
               |> Tiki.Forms.Response.changeset(
                 %{"attendee_name" => "n", "attendee_email" => "a@b.se"},
                 %{}
               )
               |> Tiki.Repo.insert()

      assert %{ticket_id: ["has already been taken"]} = errors_on(changeset)
    end

    test "deleting an event's default form nilifies events.default_form_id" do
      form = form_fixture()
      event = Tiki.Events.get_event!(form.event_id)
      {:ok, _} = event |> Ecto.Changeset.change(default_form_id: form.id) |> Tiki.Repo.update()

      {:ok, _} = Tiki.Forms.delete_form(manager_scope(form.event_id), form)

      assert Tiki.Events.get_event!(event.id).default_form_id == nil
    end
  end

  describe "archiving questions" do
    defp question_attrs(name), do: %{name: name, name_sv: name, type: "text"}

    test "removing an answered question archives it and keeps its answers" do
      response =
        response_fixture(%{form: %{questions: [question_attrs("a"), question_attrs("b")]}})

      form = Tiki.Forms.get_active_form!(response.form_id)
      [a, b] = form.questions

      assert {:ok, _} =
               Tiki.Forms.update_form(manager_scope(form.event_id), form, %{
                 "questions" => %{
                   "0" => %{"id" => a.id},
                   "1" => %{"id" => b.id}
                 },
                 "questions_drop" => ["0"]
               })

      archived = Tiki.Repo.get!(Tiki.Forms.Question, a.id)
      assert archived.archived_at

      response = Tiki.Repo.get_by!(Tiki.Forms.Response, form_id: form.id)
      assert Enum.any?(response.answers, &(&1.question_id == a.id))

      assert [%{id: id}] = Tiki.Forms.get_active_form!(form.id).questions
      assert id == b.id

      # still available for summaries and exports, labelled as archived
      all = Tiki.Forms.get_form!(form.id).questions
      assert Enum.map(all, & &1.id) == [a.id, b.id]
      assert Tiki.Forms.Question.display_name(archived) =~ "archived"
    end

    test "removing a never-saved question just drops it" do
      event = Tiki.EventsFixtures.event_fixture()

      {:ok, form} =
        Tiki.Forms.create_form(manager_scope(event), event, %{
          name: "n",
          description: "d",
          questions: [question_attrs("a")]
        })

      [a] = form.questions

      assert {:ok, form} =
               Tiki.Forms.update_form(manager_scope(form.event_id), form, %{
                 "questions" => %{"0" => %{"id" => a.id}, "1" => question_attrs("new")},
                 "questions_drop" => ["1"]
               })

      assert [%{name: "a"}] = Tiki.Forms.get_form!(form.id).questions

      assert Tiki.Repo.aggregate(
               from(q in Tiki.Forms.Question, where: q.form_id == ^form.id),
               :count
             ) == 1
    end
  end

  describe "archived questions for attendees" do
    test "an archived required question does not block submitting" do
      {ticket, form} =
        ticket_with_form_fixture([text_q("old", required: true), text_q("current")])

      [old, current] = form.questions
      archive_question!(old)

      assert {:ok, response} =
               Tiki.Forms.save_response(ticket, response_params(%{current.id => "hello"}))

      assert [%{question_id: id, values: ["hello"]}] = response.answers
      assert id == current.id
    end

    test "answers to archived questions are not stored when submitting" do
      {ticket, form} = ticket_with_form_fixture([text_q("old"), text_q("current")])
      [old, current] = form.questions
      archive_question!(old)

      assert {:error, _} =
               Tiki.Forms.save_response(
                 ticket,
                 response_params(%{old.id => "stale", current.id => "fresh"})
               )

      assert {:ok, response} =
               Tiki.Forms.save_response(ticket, response_params(%{current.id => "fresh"}))

      assert [%{values: ["fresh"]}] = response.answers
    end

    test "re-submitting drops the answer to a question archived in the meantime" do
      {ticket, form} = ticket_with_form_fixture([text_q("old"), text_q("current")])
      [old, current] = form.questions

      {:ok, _} =
        Tiki.Forms.save_response(ticket, response_params(%{old.id => "a", current.id => "b"}))

      archive_question!(old)

      assert {:ok, updated} =
               Tiki.Forms.save_response(ticket, response_params(%{current.id => "c"}))

      assert [%{values: ["c"]}] = updated.answers
    end

    test "answer_rows/2 sorts by position and hides archived by default" do
      {ticket, form} =
        ticket_with_form_fixture([text_q("first"), text_q("second"), text_q("third")])

      [first, second, third] = form.questions

      {:ok, response} =
        Tiki.Forms.save_response(
          ticket,
          response_params(%{third.id => "3", first.id => "1", second.id => "2"})
        )

      archive_question!(second)
      response = Tiki.Repo.preload(response, [form: :questions], force: true)

      assert response |> Tiki.Forms.answer_rows() |> Enum.map(& &1.values) == [["1"], ["3"]]

      assert response
             |> Tiki.Forms.answer_rows(include_archived: true)
             |> Enum.map(& &1.values) == [["1"], ["2"], ["3"]]
    end
  end

  describe "list_event_questions/2" do
    test "lists the questions of the forms the event's ticket types use, not archived ones" do
      event = Tiki.EventsFixtures.event_fixture()
      batch = Tiki.TicketsFixtures.ticket_batch_fixture(%{event: event})
      ticket_type = Tiki.TicketsFixtures.ticket_type_fixture(%{ticket_batch_id: batch.id})

      form =
        form_fixture(%{
          questions: [
            %{name: "Food", name_sv: "Mat", type: "text"},
            %{name: "Old", name_sv: "Gammal", type: "text"}
          ]
        })

      _unused = form_fixture(%{questions: [%{name: "Unused", name_sv: "Oanvänd", type: "text"}]})
      ticket_type |> Ecto.Changeset.change(form_id: form.id) |> Repo.update!()

      [food, old] = Tiki.Forms.get_form!(form.id).questions
      archive_question!(old)

      assert [%{id: id}] = Tiki.Forms.list_event_questions(manager_scope(event), event)
      assert id == food.id

      outsider = Tiki.Accounts.Scope.for_user(Tiki.AccountsFixtures.user_fixture())
      assert Tiki.Forms.list_event_questions(outsider, event) == []
    end
  end

  describe "authorization" do
    setup do
      form = form_fixture()
      event = Tiki.Events.get_event!(form.event_id)
      other_event = Tiki.EventsFixtures.event_fixture()

      %{
        form: form,
        event: event,
        outsider: Tiki.Accounts.Scope.for_user(Tiki.AccountsFixtures.user_fixture()),
        other_manager: manager_scope(other_event),
        other_event: other_event
      }
    end

    test "mutating functions reject a user without access to the event", ctx do
      %{form: form, event: event, outsider: outsider} = ctx

      assert {:error, :unauthorized} = Tiki.Forms.create_form(outsider, event, %{name: "n"})
      assert {:error, :unauthorized} = Tiki.Forms.update_form(outsider, form, %{name: "x"})
      assert {:error, :unauthorized} = Tiki.Forms.delete_form(outsider, form)
      assert {:error, :unauthorized} = Tiki.Forms.export_event_forms(outsider, event)

      assert Tiki.Forms.get_form!(form.id).name == form.name
    end

    test "a manager of another event can't update or delete the form", ctx do
      %{form: form, other_manager: other_manager} = ctx

      assert {:error, :unauthorized} = Tiki.Forms.update_form(other_manager, form, %{name: "x"})
      assert {:error, :unauthorized} = Tiki.Forms.delete_form(other_manager, form)
      assert Tiki.Forms.get_form!(form.id)
    end

    test "a hive admin may manage any event's forms", ctx do
      admin = Tiki.Accounts.Scope.for_user(Tiki.AccountsFixtures.admin_user_fixture())

      assert {:ok, _} = Tiki.Forms.update_form(admin, ctx.form, %{name: "x"})
      assert {:ok, _} = Tiki.Forms.export_event_forms(admin, ctx.event)
    end

    test "deleting a form used by a ticket type returns a changeset error" do
      ticket_type = Tiki.TicketsFixtures.ticket_type_fixture()
      form = Tiki.Forms.get_form!(ticket_type.form_id)

      assert {:error, %Ecto.Changeset{errors: [ticket_types: _]}} =
               Tiki.Forms.delete_form(manager_scope(form.event_id), form)

      assert Tiki.Forms.get_form!(form.id)
    end

    test "a form with responses can't be deleted and its responses are kept" do
      response = response_fixture()

      # Detach the form from its ticket type so only the response blocks the delete.
      Tiki.Repo.update_all(
        from(tt in Tiki.Tickets.TicketType, where: tt.form_id == ^response.form_id),
        set: [form_id: nil]
      )

      form = Tiki.Forms.get_form!(response.form_id)

      assert {:error, %Ecto.Changeset{errors: [responses: _]}} =
               Tiki.Forms.delete_form(manager_scope(form.event_id), form)

      assert Tiki.Repo.get(Tiki.Forms.Response, response.id)
    end
  end

  describe "autofill_response/1" do
    defp responses(order) do
      ticket_ids = Enum.map(order.tickets, & &1.id)

      Tiki.Repo.all(
        from r in Tiki.Forms.Response, where: r.ticket_id in ^ticket_ids, order_by: r.id
      )
    end

    test "fills in the buyer for a single ticket when the form has no questions" do
      {order, form} = paid_order_fixture([], 1)

      assert {:ok, response} = Tiki.Forms.autofill_response(order)
      assert response.form_id == form.id
      assert response.attendee_name == "Buyer Person"
      assert response.attendee_email == order.user.email
      assert response.answers == []
    end

    test "is idempotent" do
      {order, _form} = paid_order_fixture([], 1)

      assert {:ok, _} = Tiki.Forms.autofill_response(order)
      assert :skip = Tiki.Forms.autofill_response(order)
      assert [_] = responses(order)
    end

    test "keeps an existing response" do
      {order, _form} = paid_order_fixture([], 1)
      [ticket] = order.tickets
      {:ok, saved} = Tiki.Forms.save_response(ticket, response_params(%{}))

      assert :skip = Tiki.Forms.autofill_response(order)
      assert [%{id: id, attendee_name: "Test Attendee"}] = responses(order)
      assert id == saved.id
    end

    test "skips orders with several tickets" do
      {order, _form} = paid_order_fixture([], 2)

      assert :skip = Tiki.Forms.autofill_response(order)
      assert [] = responses(order)
    end

    test "skips forms with an optional question, so the buyer is asked it" do
      {order, _form} = paid_order_fixture([%{name: "Song", name_sv: "Sång", type: "text"}], 1)

      assert :skip = Tiki.Forms.autofill_response(order)
      assert [] = responses(order)
    end

    test "skips forms with an active required question" do
      {order, _form} =
        paid_order_fixture([%{name: "Song", name_sv: "Sång", type: "text", required: true}], 1)

      assert :skip = Tiki.Forms.autofill_response(order)
      assert [] = responses(order)
    end

    test "ignores archived questions" do
      {order, form} =
        paid_order_fixture([%{name: "Song", name_sv: "Sång", type: "text", required: true}], 1)

      form.questions |> hd() |> archive_question!()

      assert {:ok, _} = Tiki.Forms.autofill_response(order)
    end

    test "skips buyers without a name" do
      {order, _form} = paid_order_fixture([], 1)
      order = %{order | user: %{order.user | full_name: nil}}

      assert :skip = Tiki.Forms.autofill_response(order)
    end

    test "confirming a paid order fills in its only ticket" do
      {order, _form} = paid_order_fixture([], 1)

      Tiki.Orders.confirm_order(order)

      assert [%{attendee_name: "Buyer Person"}] = responses(order)
    end

    test "forms_with_required_questions/1" do
      {_, required} =
        ticket_with_form_fixture([%{name: "A", name_sv: "A", type: "text", required: true}])

      {_, optional} = ticket_with_form_fixture([%{name: "B", name_sv: "B", type: "text"}])

      {_, archived} =
        ticket_with_form_fixture([%{name: "C", name_sv: "C", type: "text", required: true}])

      archived.questions |> hd() |> archive_question!()

      assert Tiki.Forms.forms_with_required_questions([required.id, optional.id, archived.id]) ==
               MapSet.new([required.id])
    end
  end

  describe "checkbox questions" do
    test "a required checkbox must be ticked" do
      {ticket, form} =
        ticket_with_form_fixture([text_q("agree", type: "checkbox", required: true)])

      [question] = form.questions

      assert {:error, changeset} =
               Tiki.Forms.save_response(ticket, response_params(%{question.id => [""]}))

      assert [%{values: [_blank]}] = errors_on(changeset).answers

      assert {:ok, %{answers: [%{values: ["true"]}]}} =
               Tiki.Forms.save_response(ticket, response_params(%{question.id => ["", "true"]}))
    end

    test "only \"true\" is a valid value" do
      {ticket, form} = ticket_with_form_fixture([text_q("agree", type: "checkbox")])
      [question] = form.questions

      assert {:error, _} =
               Tiki.Forms.save_response(ticket, response_params(%{question.id => "yes"}))
    end

    test "is shown and summarized as Yes or No" do
      {ticket, form} = ticket_with_form_fixture([text_q("agree", type: "checkbox")])
      [question] = form.questions

      {:ok, ticked} = Tiki.Forms.save_response(ticket, response_params(%{question.id => "true"}))
      unticked = %{ticked | answers: [%Tiki.Forms.Answer{question_id: question.id, values: []}]}

      assert Tiki.Forms.summarize(%{form | responses: [ticked, unticked, ticked]}) ==
               %{question.id => [{"Yes", 2}, {"No", 1}]}
    end

    test "can't allow other" do
      form = form_fixture(%{questions: [text_q("agree", type: "checkbox", allow_other: true)]})
      assert [%{allow_other: false}] = form.questions
    end
  end

  describe "\"Other\" answers" do
    test "a multi select with allow_other accepts one free text value" do
      {ticket, form} = ticket_with_form_fixture([multi_q("diet", allow_other: true)])
      [question] = form.questions
      [yes, _no] = question.options

      assert {:ok, %{answers: [%{values: values}]}} =
               Tiki.Forms.save_response(
                 ticket,
                 response_params(%{question.id => [yes.id, "  Nut allergy "]})
               )

      assert values == [yes.id, "Nut allergy"]

      assert {:error, changeset} =
               Tiki.Forms.save_response(ticket, response_params(%{question.id => ["a", "b"]}))

      assert [%{values: ["Only one Other answer is allowed"]}] = errors_on(changeset).answers
    end

    test "a select with allow_other takes an option or other text, not both" do
      {ticket, form} =
        ticket_with_form_fixture([select_q("pick", allow_other: true, required: true)])

      [question] = form.questions
      [yes, _no] = question.options

      assert {:ok, %{answers: [%{values: ["Maybe"]}]}} =
               Tiki.Forms.save_response(ticket, response_params(%{question.id => ["", "Maybe"]}))

      assert {:ok, %{answers: [%{values: [id]}]}} =
               Tiki.Forms.save_response(ticket, response_params(%{question.id => [yes.id, ""]}))

      assert id == yes.id

      assert {:error, _} =
               Tiki.Forms.save_response(ticket, response_params(%{question.id => [yes.id, "x"]}))

      assert {:error, _} =
               Tiki.Forms.save_response(ticket, response_params(%{question.id => ["", ""]}))
    end

    test "without allow_other, free text is still rejected" do
      {ticket, form} = ticket_with_form_fixture([multi_q("diet", [])])
      [question] = form.questions

      assert {:error, _} =
               Tiki.Forms.save_response(ticket, response_params(%{question.id => "Other"}))
    end

    test "other text is shown and summarized as written" do
      {ticket, form} = ticket_with_form_fixture([multi_q("diet", allow_other: true)])
      [question] = form.questions
      [yes, _no] = question.options

      {:ok, response} =
        Tiki.Forms.save_response(ticket, response_params(%{question.id => [yes.id, "Kosher"]}))

      response = Tiki.Repo.preload(response, form: :questions)
      assert [%{values: ["Yes", "Kosher"]}] = Tiki.Forms.answer_rows(response)

      summary = Tiki.Forms.summarize(%{form | responses: [response]})
      assert Enum.sort(summary[question.id]) == [{"Kosher", 1}, {"Yes", 1}]
    end

    test "allow_other is cleared for questions without options" do
      form = form_fixture(%{questions: [text_q("name", allow_other: true)]})
      assert [%{allow_other: false}] = form.questions
    end
  end

  describe "archiving options" do
    # Removes `drop` (an option) from the question in the builder, keeping the rest.
    defp remove_option(form, question, drop) do
      options =
        question.options
        |> Enum.filter(&Tiki.Forms.Option.active?/1)
        |> Enum.with_index(fn o, i ->
          {to_string(i), %{"id" => o.id, "label" => o.label, "label_sv" => o.label_sv}}
        end)
        |> Map.new()

      index = Enum.find_value(options, fn {i, %{"id" => id}} -> if id == drop.id, do: i end)

      Tiki.Forms.update_form(
        manager_scope(form.event_id),
        Tiki.Forms.get_active_form!(form.id),
        %{
          "questions" => %{
            "0" => %{"id" => question.id, "options" => options, "options_drop" => [index]}
          }
        }
      )
    end

    test "removing a saved option archives it and its answers keep their label" do
      {ticket, form} = ticket_with_form_fixture([multi_q("diet", [])])
      [question] = form.questions
      [yes, no] = question.options

      {:ok, _} =
        Tiki.Forms.save_response(ticket, response_params(%{question.id => [yes.id, no.id]}))

      assert {:ok, _} = remove_option(form, question, yes)

      [question] = Tiki.Forms.get_form!(form.id).questions

      assert [%{id: yes_id, archived_at: %DateTime{}}, %{id: no_id, archived_at: nil}] =
               question.options

      assert {yes_id, no_id} == {yes.id, no.id}
      assert [%{id: ^no_id}] = Tiki.Forms.Question.active_options(question)

      form = Tiki.Forms.get_form!(form.id) |> Tiki.Repo.preload(:responses)
      [response] = form.responses
      [answer] = response.answers
      assert Tiki.Forms.display_values(question, answer) == ["Yes", "No"]

      assert Tiki.Forms.summarize(form)[question.id] |> Enum.map(&elem(&1, 0)) |> Enum.sort() == [
               "No",
               "Yes"
             ]
    end

    test "an archived option stays archived through later saves" do
      {_ticket, form} = ticket_with_form_fixture([select_q("pick")])
      [question] = form.questions
      [yes, no] = question.options

      {:ok, _} = remove_option(form, question, yes)
      [%{options: [%{archived_at: archived_at}, _]}] = Tiki.Forms.get_form!(form.id).questions

      # The builder doesn't post archived options; saving again must not delete or re-archive them.
      {:ok, _} =
        Tiki.Forms.update_form(
          manager_scope(form.event_id),
          Tiki.Forms.get_active_form!(form.id),
          %{
            "questions" => %{
              "0" => %{
                "id" => question.id,
                "options" => %{"0" => %{"id" => no.id, "label" => "No!", "label_sv" => "Nej"}}
              }
            }
          }
        )

      [question] = Tiki.Forms.get_form!(form.id).questions

      assert [%{id: id, archived_at: ^archived_at}, %{label: "No!", archived_at: nil}] =
               question.options

      assert id == yes.id
    end

    test "removing a never-saved option just drops it" do
      {_ticket, form} = ticket_with_form_fixture([select_q("pick")])
      [question] = form.questions
      [yes, no] = question.options

      {:ok, _} =
        Tiki.Forms.update_form(
          manager_scope(form.event_id),
          Tiki.Forms.get_active_form!(form.id),
          %{
            "questions" => %{
              "0" => %{
                "id" => question.id,
                "options" => %{
                  "0" => %{"id" => yes.id},
                  "1" => %{"id" => no.id},
                  "2" => %{"label" => "new", "label_sv" => "ny"}
                },
                "options_drop" => ["2"]
              }
            }
          }
        )

      [question] = Tiki.Forms.get_form!(form.id).questions
      assert Enum.map(question.options, &{&1.id, &1.archived_at}) == [{yes.id, nil}, {no.id, nil}]
    end

    test "a question needs at least one option that isn't archived" do
      {_ticket, form} = ticket_with_form_fixture([select_q("pick")])
      [question] = form.questions
      [yes, no] = question.options

      {:ok, _} = remove_option(form, question, yes)
      [question] = Tiki.Forms.get_form!(form.id).questions

      assert {:error, changeset} = remove_option(form, question, no)
      assert %{questions: [%{options: ["Add at least one option"]}]} = errors_on(changeset)
    end

    test "re-submitting drops an archived option, and it can't be chosen again" do
      {ticket, form} = ticket_with_form_fixture([multi_q("diet", [])])
      [question] = form.questions
      [yes, no] = question.options

      {:ok, _} = Tiki.Forms.save_response(ticket, response_params(%{question.id => [yes.id]}))
      {:ok, _} = remove_option(form, question, yes)

      # The attendee form doesn't show the archived option, so it isn't posted again.
      assert {:ok, %{answers: [%{values: values}]}} =
               Tiki.Forms.save_response(ticket, response_params(%{question.id => [no.id]}))

      assert values == [no.id]

      assert {:error, changeset} =
               Tiki.Forms.save_response(ticket, response_params(%{question.id => [yes.id]}))

      assert [%{values: ["Must be an available option"]}] = errors_on(changeset).answers
    end
  end

  describe "sensitive questions" do
    alias Tiki.Forms.Question

    defp sensitive_changeset(attrs) do
      Question.changeset(
        %Question{},
        Map.merge(
          %{name: "Allergies", name_sv: "Allergier", type: "text", sensitive: true},
          attrs
        )
      )
    end

    test "need a purpose in both languages" do
      changeset = sensitive_changeset(%{})
      assert %{purpose: ["can't be blank"], purpose_sv: ["can't be blank"]} = errors_on(changeset)

      assert sensitive_changeset(%{purpose: "For the caterer", purpose_sv: "Till cateringen"}).valid?
    end

    test "can't be required" do
      changeset =
        sensitive_changeset(%{purpose: "p", purpose_sv: "p", required: true})

      assert %{required: [_]} = errors_on(changeset)
    end

    defp sensitive_q(name),
      do: %{
        name: name,
        name_sv: name,
        type: "text",
        sensitive: true,
        purpose: "For the caterer",
        purpose_sv: "Till cateringen"
      }

    test "a sensitive answer needs consent, and consent is recorded" do
      {ticket, form} = ticket_with_form_fixture([sensitive_q("Allergies")])
      [allergies] = form.questions

      assert {:error, changeset} =
               Tiki.Forms.save_response(ticket, response_params(%{allergies.id => "Nuts"}))

      assert %{sensitive_consent: [_]} = errors_on(changeset)

      {:ok, response} =
        Tiki.Forms.save_response(
          ticket,
          response_params(%{allergies.id => "Nuts"}, %{"sensitive_consent" => "true"})
        )

      assert %DateTime{} = response.sensitive_consent_at
    end

    test "leaving sensitive questions empty needs no consent" do
      {ticket, form} = ticket_with_form_fixture([sensitive_q("Allergies"), text_q("Name")])
      [allergies, name] = form.questions

      assert {:ok, %{sensitive_consent_at: nil}} =
               Tiki.Forms.save_response(
                 ticket,
                 response_params(%{allergies.id => "", name.id => "Anna"})
               )
    end

    test "consent keeps its first time and is cleared when withdrawn" do
      {ticket, form} = ticket_with_form_fixture([sensitive_q("Allergies")])
      [allergies] = form.questions
      consent = %{"sensitive_consent" => "true"}

      {:ok, first} =
        Tiki.Forms.save_response(ticket, response_params(%{allergies.id => "Nuts"}, consent))

      earlier = DateTime.add(first.sensitive_consent_at, -3600)
      Repo.update!(Ecto.Changeset.change(first, sensitive_consent_at: earlier))

      {:ok, again} =
        Tiki.Forms.save_response(ticket, response_params(%{allergies.id => "Peanuts"}, consent))

      assert again.sensitive_consent_at == earlier

      {:ok, withdrawn} =
        Tiki.Forms.save_response(
          ticket,
          response_params(%{allergies.id => ""}, %{"sensitive_consent" => "false"})
        )

      assert withdrawn.sensitive_consent_at == nil
    end

    test "the consent checkbox starts ticked when consent was given" do
      {ticket, form} = ticket_with_form_fixture([sensitive_q("Allergies")])
      [allergies] = form.questions

      {:ok, _} =
        Tiki.Forms.save_response(
          ticket,
          response_params(%{allergies.id => "Nuts"}, %{"sensitive_consent" => "true"})
        )

      {form, response} = Tiki.Forms.form_and_response(ticket)
      changeset = Tiki.Forms.change_response(form, response)
      assert Ecto.Changeset.get_field(changeset, :sensitive_consent)
    end

    test "the purpose is localized" do
      question = %Question{name: "Q", name_sv: "F", purpose: "Why", purpose_sv: "Varför"}

      Gettext.with_locale(TikiWeb.Gettext, "sv", fn ->
        assert %{purpose: "Varför"} = Tiki.Localizer.localize(question)
      end)
    end
  end

  describe "anonymization_date/1" do
    alias Tiki.Events.Event

    defp at(iso), do: iso |> DateTime.from_iso8601() |> elem(1)

    test "is 30 days after the event ends" do
      event = %Event{start_time: at("2027-03-01T18:00:00Z"), end_time: at("2027-03-02T02:00:00Z")}
      assert Tiki.Forms.anonymization_date(event) == ~D[2027-04-01]
    end

    test "falls back to the start time" do
      event = %Event{start_time: at("2027-03-01T18:00:00Z"), end_time: nil}
      assert Tiki.Forms.anonymization_date(event) == ~D[2027-03-31]
    end

    test "is never before 2027-02-01 by default" do
      event = %Event{start_time: at("2026-01-01T18:00:00Z"), end_time: nil}
      Application.delete_env(:tiki, :forms_anonymize_from)
      on_exit(fn -> Application.put_env(:tiki, :forms_anonymize_from, ~D[2000-01-01]) end)

      assert Tiki.Forms.anonymization_date(event) == ~D[2027-02-01]
    end

    test "anonymized?/1 is true from the anonymization date" do
      ended = %Event{start_time: at("2026-01-01T18:00:00Z"), end_time: nil}
      upcoming = %Event{start_time: DateTime.add(DateTime.utc_now(), 1, :day), end_time: nil}

      assert Tiki.Forms.anonymized?(ended)
      refute Tiki.Forms.anonymized?(upcoming)
    end
  end
end
