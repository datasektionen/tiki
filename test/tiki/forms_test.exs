defmodule Tiki.FormsTest do
  use Tiki.DataCase
  import Ecto.Query

  describe "form" do
    import Tiki.FormsFixtures

    test "list_forms_for_event/1 returns all forms" do
      form = form_fixture()
      assert form in Tiki.Forms.list_forms_for_event(form.event_id)
    end

    test "create_form/1 with valid data creates a form" do
      event = Tiki.EventsFixtures.event_fixture()

      assert {:ok, %Tiki.Forms.Form{}} =
               Tiki.Forms.create_form(event.id, %{
                 description: "some description",
                 name: "some name"
               })
    end

    test "create_form/1 with questions creates a form with questions" do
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
               Tiki.Forms.create_form(event.id, attrs)
    end

    test "create_form/1 with invalid data returns an invalid changeset" do
      event = Tiki.EventsFixtures.event_fixture()
      assert {:error, %Ecto.Changeset{valid?: false}} = Tiki.Forms.create_form(event.id, %{})
    end

    test "create_form/1 with a blank option label in one language returns an invalid changeset" do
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
               Tiki.Forms.create_form(event.id, attrs)
    end

    test "update_form/2 with valid data updates the form" do
      form = form_fixture()

      assert {:ok, %Tiki.Forms.Form{} = form} =
               Tiki.Forms.update_form(form, %{name: "New name"})

      assert form.name == "New name"
    end

    test "delete_form/1 deletes the form" do
      form = form_fixture()
      assert {:ok, %Tiki.Forms.Form{}} = Tiki.Forms.delete_form(form)
      assert_raise Ecto.NoResultsError, fn -> Tiki.Forms.get_form!(form.id) end
    end

    test "change_form/1 returns a form changeset" do
      form = form_fixture()
      assert %Ecto.Changeset{} = Tiki.Forms.change_form(form)
    end

    test "get_form_changeset!/2 with valid data returns a valid changeset" do
      attrs = %{
        questions: [
          %{
            name: "Quesiton name",
            name_sv: "Frågans namn",
            type: "text",
            required: true
          },
          %{
            name: "Quesiton 2",
            name_sv: "Fråga 2",
            type: "select",
            options: [
              %{label: "option 1", label_sv: "alternativ 1"},
              %{label: "option 2", label_sv: "alternativ 2"}
            ]
          },
          %{
            name: "Quesiton 3",
            name_sv: "Fråga 3",
            type: "multi_select",
            required: true,
            options: [
              %{label: "alternative 1", label_sv: "alternativ 1"},
              %{label: "alternative 2", label_sv: "alternativ 2"}
            ]
          }
        ]
      }

      form = form_fixture(attrs)
      question_ids = Enum.map(form.questions, & &1.id)

      response = %Tiki.Forms.Response{
        question_responses: [
          %{question_id: Enum.at(question_ids, 0), answer: "Answer 1"},
          %{question_id: Enum.at(question_ids, 1), answer: "option 1"},
          %{
            question_id: Enum.at(question_ids, 2),
            answer: ["alternative 1", "alternative 2"]
          }
        ]
      }

      assert %Ecto.Changeset{valid?: true} = Tiki.Forms.get_form_changeset!(form.id, response)
    end

    test "get_form_changeset!/2 with valid bilingual data returns a valid changeset" do
      attrs = %{
        questions: [
          %{
            name: "Quesiton 2",
            name_sv: "Fråga 2",
            type: "select",
            options: [
              %{label: "option 1", label_sv: "alternativ 1"},
              %{label: "option 2", label_sv: "alternativ 2"}
            ]
          },
          %{
            name: "Quesiton 3",
            name_sv: "Fråga 3",
            type: "multi_select",
            required: true,
            options: [
              %{label: "alternative 1", label_sv: "svarsalternativ 1"},
              %{label: "alternative 2", label_sv: "svarsalternativ 2"}
            ]
          }
        ]
      }

      form = form_fixture(attrs)
      question_ids = Enum.map(form.questions, & &1.id)

      response = %Tiki.Forms.Response{
        question_responses: [
          %{question_id: Enum.at(question_ids, 0), answer: "alternativ 1"},
          %{
            question_id: Enum.at(question_ids, 1),
            answer: ["svarsalternativ 1", "svarsalternativ 2"]
          }
        ]
      }

      assert %Ecto.Changeset{valid?: true} = Tiki.Forms.get_form_changeset!(form.id, response)
    end

    test "get_form_changeset!/2 without required data returns an invalid changeset" do
      attrs = %{
        questions: [
          %{
            name: "Quesiton 3",
            name_sv: "Fråga 3",
            type: "multi_select",
            required: true,
            options: [
              %{label: "option 1", label_sv: "alternativ 1"},
              %{label: "option 2", label_sv: "alternativ 2"}
            ]
          }
        ]
      }

      form = form_fixture(attrs)

      response = %Tiki.Forms.Response{
        question_responses: []
      }

      assert %Ecto.Changeset{valid?: false} =
               changeset = Tiki.Forms.get_form_changeset!(form.id, response)

      assert Enum.count(changeset.errors) == 1

      assert [{"can't be blank", [validation: :required]}] ==
               Enum.map(changeset.errors, fn {_, value} -> value end)
    end

    test "get_form_changeset!/2 with invalid option returns an invalid changeset" do
      attrs = %{
        questions: [
          %{
            name: "Quesiton 3",
            name_sv: "Fråga 3",
            type: "select",
            options: [
              %{label: "option 1", label_sv: "alternativ 1"},
              %{label: "option 2", label_sv: "alternativ 2"}
            ]
          }
        ]
      }

      form = form_fixture(attrs)
      question_ids = Enum.map(form.questions, & &1.id)

      response = %Tiki.Forms.Response{
        question_responses: [
          %{question_id: Enum.at(question_ids, 0), answer: "Not a valid option"}
        ]
      }

      assert %Ecto.Changeset{valid?: false} =
               changeset = Tiki.Forms.get_form_changeset!(form.id, response)

      assert Enum.count(changeset.errors) == 1

      assert [{"value must be an available option", _}] =
               Enum.map(changeset.errors, fn {_, value} -> value end)
    end

    test "get_form_changeset!/2 with no selected multi_select option returns an invalid changeset" do
      attrs = %{
        questions: [
          %{
            name: "Quesiton 3",
            name_sv: "Fråga 3",
            type: "multi_select",
            options: [
              %{label: "option 1", label_sv: "alternativ 1"},
              %{label: "option 2", label_sv: "alternativ 2"}
            ],
            required: true
          }
        ]
      }

      form = form_fixture(attrs)
      question_ids = Enum.map(form.questions, & &1.id)

      response = %Tiki.Forms.Response{
        question_responses: [
          %{question_id: Enum.at(question_ids, 0), answer: ["option 1", "not an option"]}
        ]
      }

      assert %Ecto.Changeset{valid?: false} =
               changeset = Tiki.Forms.get_form_changeset!(form.id, response)

      assert Enum.count(changeset.errors) == 1

      assert [{"all values must be available options", _}] =
               Enum.map(changeset.errors, fn {_, value} -> value end)
    end

    test "get_form_changeset!/2 with invalid selected multi_select option returns an invalid changeset" do
      attrs = %{
        questions: [
          %{
            name: "Quesiton 3",
            name_sv: "Fråga 3",
            type: "multi_select",
            options: [
              %{label: "option 1", label_sv: "alternativ 1"},
              %{label: "option 2", label_sv: "alternativ 2"}
            ],
            required: true
          }
        ]
      }

      form = form_fixture(attrs)

      response = %Tiki.Forms.Response{
        question_responses: []
      }

      assert %Ecto.Changeset{valid?: false} =
               changeset = Tiki.Forms.get_form_changeset!(form.id, response)

      assert Enum.count(changeset.errors) == 1

      assert [{"can't be blank", _}] =
               Enum.map(changeset.errors, fn {_, value} -> value end)
    end

    test "submit_response/3 with valid data submits the form" do
      attrs = %{
        questions: [
          %{
            name: "Quesiton name",
            name_sv: "Frågans namn",
            type: "text",
            required: true
          },
          %{
            name: "Quesiton name 2",
            name_sv: "Frågans namn 2",
            type: "multi_select",
            options: [
              %{label: "option 1", label_sv: "alternativ 1"},
              %{label: "option 2", label_sv: "alternativ 2"}
            ]
          }
        ]
      }

      form = form_fixture(attrs)
      ticket = Tiki.OrdersFixtures.ticket_fixture()
      question_ids = Enum.map(form.questions, & &1.id)

      response = %Tiki.Forms.Response{
        form_id: form.id,
        question_responses: [
          %{question_id: Enum.at(question_ids, 0), answer: "Answer 1"},
          %{question_id: Enum.at(question_ids, 1), answer: ["option 1", "option 2"]}
        ]
      }

      assert {:ok, %Tiki.Forms.Response{} = response} =
               Tiki.Forms.submit_response(form.id, ticket.id, response)

      assert Enum.count(response.question_responses) == 2
      assert Enum.at(response.question_responses, 0).answer == "Answer 1"
      assert Enum.at(response.question_responses, 1).multi_answer == ["option 1", "option 2"]
      assert response.ticket_id == ticket.id
      assert response.form_id == form.id
    end

    test "submit_response/3 with invalid data returns a changeset" do
      attrs = %{
        questions: [
          %{
            name: "Quesiton name",
            name_sv: "Frågans namn",
            type: "text",
            required: true
          }
        ]
      }

      form = form_fixture(attrs)
      ticket = Tiki.OrdersFixtures.ticket_fixture()

      response = %{question_responses: []}

      assert {:error, %Ecto.Changeset{valid?: false}} =
               Tiki.Forms.submit_response(form.id, ticket.id, response)
    end

    test "submit_response/3 with invalid form returns a changeset" do
      response = %{
        question_responses: []
      }

      assert {:error, "form not found"} = Tiki.Forms.submit_response(123_123, 1231, response)
    end

    test "update_form_response/3 with valid data updates the form response" do
      attrs = %{
        form: %{
          questions: [
            %{
              name: "Quesiton name",
              name_sv: "Frågans namn",
              type: "text",
              required: true
            }
          ]
        }
      }

      response = response_fixture(attrs)
      form = Tiki.Forms.get_form!(response.form_id) |> Tiki.Repo.preload(:questions)
      question_ids = Enum.map(form.questions, & &1.id)

      response_attrs = %Tiki.Forms.Response{
        form_id: form.id,
        question_responses: [
          %{question_id: Enum.at(question_ids, 0), answer: "Coolest answer ever"}
        ]
      }

      assert {:ok, %Tiki.Forms.Response{} = response} =
               Tiki.Forms.update_form_response(response, response_attrs)

      assert Enum.count(response.question_responses) == 1
      assert Enum.at(response.question_responses, 0).answer == "Coolest answer ever"
    end

    test "update_form_response/3 with invalid data returns an invalid changeset" do
      attrs = %{
        form: %{
          questions: [
            %{
              name: "Quesiton name",
              name_sv: "Frågans namn",
              type: "text",
              required: true
            }
          ]
        }
      }

      response = response_fixture(attrs)
      form = Tiki.Forms.get_form!(response.form_id)

      response_attrs = %Tiki.Forms.Response{
        form_id: form.id,
        question_responses: []
      }

      assert {:error, %Ecto.Changeset{valid?: false}} =
               Tiki.Forms.update_form_response(response, response_attrs)
    end

    test "Tiki.Forms.QuestionResponse implements Phoenix.HTML.Safe" do
      assert "Answer 1" ==
               Phoenix.HTML.Safe.to_iodata(%Tiki.Forms.QuestionResponse{
                 question_id: 1,
                 answer: "Answer 1"
               })

      assert "Answer 1, Answer 2" ==
               Phoenix.HTML.Safe.to_iodata(%Tiki.Forms.QuestionResponse{
                 question_id: 1,
                 multi_answer: ["Answer 1", "Answer 2"]
               })

      assert "" ==
               Phoenix.HTML.Safe.to_iodata(%Tiki.Forms.QuestionResponse{
                 question_id: 1
               })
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

      assert {:error, %Ecto.Changeset{valid?: false}} = Tiki.Forms.create_form(event.id, attrs)
    end

    test "options get stable ids that survive an update" do
      event = Tiki.EventsFixtures.event_fixture()

      {:ok, form} =
        Tiki.Forms.create_form(event.id, %{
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
        Tiki.Forms.update_form(Tiki.Forms.get_active_form!(form.id), %{
          "questions" => %{
            "0" => %{
              "id" => question.id,
              "options" => %{
                "0" => %{"id" => a.id, "label" => "a renamed", "label_sv" => "A"},
                "1" => %{"id" => b.id, "label" => "b", "label_sv" => "B"}
              }
            }
          }
        })

      [question] = Tiki.Forms.get_form!(form.id).questions
      assert [%{id: id1, label: "a renamed"}, %{id: id2}] = question.options
      assert {id1, id2} == {a.id, b.id}
    end
  end

  describe "form schema schema refactor" do
    import Tiki.FormsFixtures

    defp q(name), do: %{name: name, name_sv: name, type: "text"}

    test "questions keep the order they were submitted in" do
      event = Tiki.EventsFixtures.event_fixture()

      {:ok, form} =
        Tiki.Forms.create_form(event.id, %{
          name: "n",
          description: "d",
          questions: [q("c"), q("a"), q("b")]
        })

      assert Enum.map(form.questions, & &1.position) == [0, 1, 2]
      assert Enum.map(Tiki.Forms.get_form!(form.id).questions, & &1.name) == ["c", "a", "b"]
    end

    test "update_form/2 reassigns positions from the new order" do
      event = Tiki.EventsFixtures.event_fixture()

      {:ok, form} =
        Tiki.Forms.create_form(event.id, %{
          name: "n",
          description: "d",
          questions: [q("a"), q("b"), q("c")]
        })

      [a, b, c] = form.questions

      {:ok, _} =
        Tiki.Forms.update_form(form, %{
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
               %Tiki.Forms.Response{}
               |> Tiki.Forms.Response.changeset(%{
                 form_id: response.form_id,
                 ticket_id: response.ticket_id
               })
               |> Tiki.Repo.insert()

      assert %{ticket_id: ["has already been taken"]} = errors_on(changeset)
    end

    test "deleting an event's default form nilifies events.default_form_id" do
      form = form_fixture()
      event = Tiki.Events.get_event!(form.event_id)
      {:ok, _} = event |> Ecto.Changeset.change(default_form_id: form.id) |> Tiki.Repo.update()

      {:ok, _} = Tiki.Forms.delete_form(form)

      assert Tiki.Events.get_event!(event.id).default_form_id == nil
    end
  end

  describe "archiving questions" do
    import Tiki.FormsFixtures

    defp question_attrs(name), do: %{name: name, name_sv: name, type: "text"}

    test "removing an answered question archives it and keeps its answers" do
      response =
        response_fixture(%{form: %{questions: [question_attrs("a"), question_attrs("b")]}})

      form = Tiki.Forms.get_active_form!(response.form_id)
      [a, b] = form.questions

      assert {:ok, _} =
               Tiki.Forms.update_form(form, %{
                 "questions" => %{
                   "0" => %{"id" => a.id},
                   "1" => %{"id" => b.id}
                 },
                 "questions_drop" => ["0"]
               })

      archived = Tiki.Repo.get!(Tiki.Forms.Question, a.id)
      assert archived.archived_at

      assert Tiki.Repo.aggregate(
               from(qr in Tiki.Forms.QuestionResponse, where: qr.question_id == ^a.id),
               :count
             ) == 1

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
        Tiki.Forms.create_form(event.id, %{
          name: "n",
          description: "d",
          questions: [question_attrs("a")]
        })

      [a] = form.questions

      assert {:ok, form} =
               Tiki.Forms.update_form(form, %{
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
    import Tiki.FormsFixtures

    defp text_q(name, opts \\ []),
      do: Map.merge(%{name: name, name_sv: name, type: "text"}, Map.new(opts))

    test "an archived required question does not block submitting" do
      {ticket, form} =
        ticket_with_form_fixture([text_q("old", required: true), text_q("current")])

      [old, current] = form.questions
      archive_question!(old)

      assert {:ok, response} =
               Tiki.Forms.submit_response(form.id, ticket.id, %{
                 "#{current.id}" => "hello"
               })

      assert [%{question_id: id, answer: "hello"}] = response.question_responses
      assert id == current.id
    end

    test "answers to archived questions are not stored when submitting" do
      {ticket, form} = ticket_with_form_fixture([text_q("old"), text_q("current")])
      [old, current] = form.questions
      archive_question!(old)

      assert {:ok, response} =
               Tiki.Forms.submit_response(form.id, ticket.id, %{
                 "#{old.id}" => "stale",
                 "#{current.id}" => "fresh"
               })

      assert [%{answer: "fresh"}] = response.question_responses
    end

    test "re-submitting drops the answer to a question archived in the meantime" do
      {ticket, form} = ticket_with_form_fixture([text_q("old"), text_q("current")])
      [old, current] = form.questions

      {:ok, response} =
        Tiki.Forms.submit_response(form.id, ticket.id, %{
          "#{old.id}" => "a",
          "#{current.id}" => "b"
        })

      archive_question!(old)

      assert {:ok, updated} =
               Tiki.Forms.update_form_response(response, %{"#{current.id}" => "c"})

      assert [%{answer: "c"}] = updated.question_responses
    end

    test "ordered_question_responses/2 sorts by position and hides archived by default" do
      {ticket, form} =
        ticket_with_form_fixture([text_q("first"), text_q("second"), text_q("third")])

      [first, second, third] = form.questions

      # answered out of order
      {:ok, response} =
        Tiki.Forms.submit_response(form.id, ticket.id, %{
          "#{third.id}" => "3",
          "#{first.id}" => "1",
          "#{second.id}" => "2"
        })

      archive_question!(second)

      response = Tiki.Repo.preload(response, [question_responses: :question], force: true)

      assert response |> Tiki.Forms.ordered_question_responses() |> Enum.map(& &1.answer) ==
               ["1", "3"]

      assert response
             |> Tiki.Forms.ordered_question_responses(include_archived: true)
             |> Enum.map(& &1.answer) == ["1", "2", "3"]
    end
  end
end
