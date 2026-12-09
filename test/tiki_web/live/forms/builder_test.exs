defmodule TikiWeb.Forms.BuilderTest do
  use TikiWeb.ConnCase

  import Phoenix.LiveViewTest
  import Ecto.Query
  import Tiki.FormsFixtures

  alias Tiki.Forms.Question
  alias TikiWeb.FormsLiveHelpers

  setup :register_and_log_in_user

  defp q(name), do: %{name: name, name_sv: name, type: "text"}

  defp question_names(view) do
    view
    |> render()
    |> LazyHTML.from_fragment()
    |> LazyHTML.query(~s|input[name^="form[questions]"][name$="[name]"]|)
    |> LazyHTML.attribute("value")
  end

  describe "options" do
    setup %{conn: conn, user: user} do
      event = Tiki.EventsFixtures.event_fixture()
      %{event: event, conn: FormsLiveHelpers.as_team_admin(conn, user, event)}
    end

    defp select_params(options, extra) do
      %{
        "form" => %{
          "name" => "n",
          "questions" => %{
            "0" =>
              Map.merge(
                %{"name" => "Q", "name_sv" => "F", "type" => "select", "options" => options},
                extra
              )
          },
          "questions_sort" => ["0"]
        }
      }
    end

    test "can add and remove an option", %{conn: conn, event: event} do
      {:ok, view, _html} = live(conn, ~p"/admin/events/#{event}/forms/new")

      render_change(view, "validate", select_params(%{}, %{"options_sort" => ["new", "new"]}))
      assert has_element?(view, ~s|input[name="form[questions][0][options][0][label]"]|)
      assert has_element?(view, ~s|input[name="form[questions][0][options][1][label]"]|)

      render_change(
        view,
        "validate",
        select_params(
          %{
            "0" => %{"label" => "a", "label_sv" => "A"},
            "1" => %{"label" => "b", "label_sv" => "B"}
          },
          %{"options_sort" => ["0", "1"], "options_drop" => ["0"]}
        )
      )

      refute has_element?(view, ~s|input[name="form[questions][0][options][1][label]"]|)

      assert has_element?(
               view,
               ~s|input[name="form[questions][0][options][0][label]"][value="b"]|
             )
    end

    test "a blank option label is rejected", %{conn: conn, event: event} do
      {:ok, view, _html} = live(conn, ~p"/admin/events/#{event}/forms/new")
      before = Tiki.Repo.aggregate(Tiki.Forms.Form, :count)

      html =
        render_submit(
          view,
          "save",
          select_params(%{"0" => %{"label" => "a", "label_sv" => ""}}, %{"options_sort" => ["0"]})
        )

      assert html =~ "form-form"
      assert has_element?(view, ~s|input[name="form[questions][0][options][0][label_sv]"]|)
      assert Tiki.Repo.aggregate(Tiki.Forms.Form, :count) == before
    end
  end

  describe "new form" do
    setup %{conn: conn, user: user} do
      event = Tiki.EventsFixtures.event_fixture()
      %{event: event, conn: FormsLiveHelpers.as_team_admin(conn, user, event)}
    end

    test "starts with name and email questions", %{conn: conn, event: event} do
      {:ok, view, _html} = live(conn, ~p"/admin/events/#{event}/forms/new")

      assert has_element?(view, "#form-form")
      assert has_element?(view, ~s|input[name="form[questions][0][name]"]|)
      assert has_element?(view, ~s|input[name="form[questions][1][name]"]|)
      refute has_element?(view, ~s|input[name="form[questions][2][name]"]|)
    end

    test "shows validation errors for a blank name", %{conn: conn, event: event} do
      {:ok, view, _html} = live(conn, ~p"/admin/events/#{event}/forms/new")

      refute has_element?(view, "#form_name ~ p")
      view |> form("#form-form", form: %{name: ""}) |> render_change()
      assert has_element?(view, "#form_name ~ p")
    end

    test "can add a question", %{conn: conn, event: event} do
      {:ok, view, _html} = live(conn, ~p"/admin/events/#{event}/forms/new")

      render_change(view, "validate", %{
        "form" => %{
          "name" => "n",
          "questions" => %{"0" => %{"name" => "a"}, "1" => %{"name" => "b"}},
          "questions_sort" => ["0", "1", "new"]
        }
      })

      assert has_element?(view, ~s|input[name="form[questions][2][name]"]|)
    end

    test "creates the form and returns to the list", %{conn: conn, event: event} do
      {:ok, view, _html} = live(conn, ~p"/admin/events/#{event}/forms/new")

      view
      |> form("#form-form",
        form: %{
          name: "Registration",
          description: "Tell us about you",
          description_sv: "Berätta om dig",
          questions: %{
            "0" => %{name: "Name", name_sv: "Namn"},
            "1" => %{name: "Email", name_sv: "E-post"}
          }
        }
      )
      |> render_submit()

      assert_redirect(view, ~p"/admin/events/#{event}/forms")

      form =
        Tiki.Forms.list_forms_for_event(event.id)
        |> Enum.find(&(&1.name == "Registration"))
        |> Map.fetch!(:id)
        |> Tiki.Forms.get_form!()

      assert Enum.map(form.questions, & &1.name) == ["Name", "Email"]
    end
  end

  describe "edit form" do
    setup %{conn: conn, user: user} do
      response =
        response_fixture(%{form: %{questions: [q("first"), q("second"), q("third")]}})

      form = Tiki.Forms.get_form!(response.form_id)
      event = Tiki.Events.get_event!(form.event_id)
      %{form: form, event: event, conn: FormsLiveHelpers.as_team_admin(conn, user, event)}
    end

    test "shows the questions in order", %{conn: conn, event: event, form: form} do
      {:ok, view, _html} = live(conn, ~p"/admin/events/#{event}/forms/#{form}/edit")

      assert question_names(view) == ["first", "second", "third"]
    end

    test "reordering and saving keeps the new order", %{conn: conn, event: event, form: form} do
      {:ok, view, _html} = live(conn, ~p"/admin/events/#{event}/forms/#{form}/edit")
      [a, b, c] = form.questions

      render_submit(view, "save", %{
        "form" => %{
          "name" => form.name,
          "description" => form.description,
          "questions" => %{
            "0" => %{"id" => a.id},
            "1" => %{"id" => b.id},
            "2" => %{"id" => c.id}
          },
          "questions_sort" => ["2", "0", "1"]
        }
      })

      assert_redirect(view, ~p"/admin/events/#{event}/forms")

      assert Enum.map(Tiki.Forms.get_form!(form.id).questions, & &1.name) == [
               "third",
               "first",
               "second"
             ]
    end

    test "removing a saved question asks for confirmation", %{
      conn: conn,
      event: event,
      form: form
    } do
      {:ok, view, _html} = live(conn, ~p"/admin/events/#{event}/forms/#{form}/edit")

      assert has_element?(view, "#remove-question-0[data-confirm]")
      assert has_element?(view, "#remove-question-2[data-confirm]")
    end

    test "removing an unsaved question needs no confirmation", %{
      conn: conn,
      event: event,
      form: form
    } do
      {:ok, view, _html} = live(conn, ~p"/admin/events/#{event}/forms/#{form}/edit")

      render_change(view, "validate", %{
        "form" => %{
          "questions" => %{"0" => %{"id" => hd(form.questions).id}},
          "questions_sort" => ["0", "new"]
        }
      })

      assert has_element?(view, "#remove-question-0[data-confirm]")
      assert has_element?(view, "#remove-question-1")
      refute has_element?(view, "#remove-question-1[data-confirm]")
    end

    test "clicking remove hides the question right away", %{conn: conn, event: event, form: form} do
      {:ok, view, _html} = live(conn, ~p"/admin/events/#{event}/forms/#{form}/edit")

      # the trash button dispatches a form change with its name/value
      view |> form("#form-form") |> render_change(%{"form" => %{"questions_drop" => ["1"]}})

      assert question_names(view) == ["first", "third"]
    end

    test "removing an answered question archives it and keeps its answers", %{
      conn: conn,
      event: event,
      form: form
    } do
      [a | _] = form.questions
      {:ok, view, _html} = live(conn, ~p"/admin/events/#{event}/forms/#{form}/edit")

      view |> form("#form-form") |> render_submit(%{"form" => %{"questions_drop" => ["0"]}})

      assert_redirect(view, ~p"/admin/events/#{event}/forms")
      assert Tiki.Repo.get!(Question, a.id).archived_at

      assert Tiki.Repo.aggregate(
               from(qr in Tiki.Forms.QuestionResponse, where: qr.question_id == ^a.id),
               :count
             ) == 1

      {:ok, view, _html} = live(conn, ~p"/admin/events/#{event}/forms/#{form}/edit")
      assert question_names(view) == ["second", "third"]
    end

    test "a form cannot be opened through another event's path", %{
      conn: conn,
      user: user,
      form: form
    } do
      other = Tiki.EventsFixtures.event_fixture()
      conn = FormsLiveHelpers.as_team_admin(conn, user, other)

      assert {:error, {:redirect, %{flash: %{"error" => _}}}} =
               live(conn, ~p"/admin/events/#{other}/forms/#{form}/edit")
    end
  end
end
