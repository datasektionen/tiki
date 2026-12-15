defmodule TikiWeb.Forms.BuilderTest do
  use TikiWeb.ConnCase

  import Phoenix.LiveViewTest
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

    test "starts without questions", %{conn: conn, event: event} do
      {:ok, view, _html} = live(conn, ~p"/admin/events/#{event}/forms/new")

      assert has_element?(view, "#form-form")
      refute has_element?(view, ~s|input[name="form[questions][0][name]"]|)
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

    test "offers \"Allow other\" only for select questions", %{conn: conn, event: event} do
      {:ok, view, _html} = live(conn, ~p"/admin/events/#{event}/forms/new")

      render_change(view, "validate", select_params(%{}, %{"options_sort" => ["new"]}))
      assert has_element?(view, ~s|input[name="form[questions][0][allow_other]"]|)

      render_change(view, "validate", %{
        "form" => %{
          "name" => "n",
          "questions" => %{"0" => %{"name" => "Q", "type" => "checkbox"}},
          "questions_sort" => ["0"]
        }
      })

      refute has_element?(view, ~s|input[name="form[questions][0][allow_other]"]|)

      assert has_element?(
               view,
               ~s|select[name="form[questions][0][type]"] option[value="checkbox"]|
             )
    end

    test "saves a select question that allows other", %{conn: conn, event: event} do
      {:ok, view, _html} = live(conn, ~p"/admin/events/#{event}/forms/new")

      params =
        select_params(%{"0" => %{"label" => "Vegan", "label_sv" => "Vegansk"}}, %{
          "allow_other" => "true",
          "options_sort" => ["0"]
        })

      params =
        Map.update!(params, "form", fn form ->
          Map.merge(form, %{"name" => "Diet form", "description" => "d", "description_sv" => "d"})
        end)

      render_submit(view, "save", params)
      assert_redirect(view, ~p"/admin/events/#{event}/forms")

      form =
        Tiki.Forms.list_forms_for_event(event.id)
        |> Enum.find(&(&1.name == "Diet form"))
        |> Map.fetch!(:id)
        |> Tiki.Forms.get_form!()

      assert [%Question{type: :select, allow_other: true}] = form.questions
    end

    test "creates the form and returns to the list", %{conn: conn, event: event} do
      {:ok, view, _html} = live(conn, ~p"/admin/events/#{event}/forms/new")

      render_submit(view, "save", %{
        "form" => %{
          "name" => "Registration",
          "description" => "Tell us about you",
          "description_sv" => "Berätta om dig",
          "questions" => %{
            "0" => %{"name" => "Diet", "name_sv" => "Kost", "type" => "text"}
          },
          "questions_sort" => ["0"]
        }
      })

      assert_redirect(view, ~p"/admin/events/#{event}/forms")

      form =
        Tiki.Forms.list_forms_for_event(event.id)
        |> Enum.find(&(&1.name == "Registration"))
        |> Map.fetch!(:id)
        |> Tiki.Forms.get_form!()

      assert Enum.map(form.questions, & &1.name) == ["Diet"]
    end
  end

  describe "sensitive questions" do
    setup %{conn: conn, user: user} do
      event = Tiki.EventsFixtures.event_fixture()
      %{event: event, conn: FormsLiveHelpers.as_team_admin(conn, user, event)}
    end

    defp question_params(question) do
      %{
        "form" => %{
          "name" => "Diet form",
          "description" => "d",
          "description_sv" => "d",
          "questions" => %{
            "0" =>
              Map.merge(
                %{"name" => "Allergies", "name_sv" => "Allergier", "type" => "text"},
                question
              )
          },
          "questions_sort" => ["0"]
        }
      }
    end

    test "marking a question sensitive asks for a purpose and disables required", %{
      conn: conn,
      event: event
    } do
      {:ok, view, _html} = live(conn, ~p"/admin/events/#{event}/forms/new")

      render_change(view, "validate", question_params(%{"sensitive" => "false"}))
      refute has_element?(view, ~s|input[name="form[questions][0][purpose]"]|)
      refute has_element?(view, ~s|input[name="form[questions][0][required]"][disabled]|)

      render_change(view, "validate", question_params(%{"sensitive" => "true"}))
      assert has_element?(view, ~s|input[name="form[questions][0][purpose]"]|)
      assert has_element?(view, ~s|input[name="form[questions][0][purpose_sv]"]|)
      assert has_element?(view, ~s|input[name="form[questions][0][required]"][disabled]|)
    end

    test "saving a sensitive question unticks required", %{conn: conn, event: event} do
      {:ok, view, _html} = live(conn, ~p"/admin/events/#{event}/forms/new")

      render_submit(
        view,
        "save",
        question_params(%{
          "sensitive" => "true",
          "required" => "true",
          "purpose" => "For the caterer",
          "purpose_sv" => "Till cateringen"
        })
      )

      assert_redirect(view, ~p"/admin/events/#{event}/forms")

      form = Enum.find(Tiki.Forms.list_forms_for_event(event.id), &(&1.name == "Diet form"))

      assert [
               %Question{
                 sensitive: true,
                 required: false,
                 purpose: "For the caterer",
                 purpose_sv: "Till cateringen"
               }
             ] = Tiki.Forms.get_form!(form.id).questions
    end

    test "a sensitive question without a purpose is not saved", %{conn: conn, event: event} do
      {:ok, view, _html} = live(conn, ~p"/admin/events/#{event}/forms/new")

      render_submit(
        view,
        "save",
        question_params(%{"sensitive" => "true", "purpose" => "", "purpose_sv" => ""})
      )

      assert has_element?(view, "#form_questions_0_purpose ~ p")
      refute Enum.any?(Tiki.Forms.list_forms_for_event(event.id), &(&1.name == "Diet form"))
    end
  end

  describe "presets" do
    setup %{conn: conn, user: user} do
      event = Tiki.EventsFixtures.event_fixture()
      %{event: event, conn: FormsLiveHelpers.as_team_admin(conn, user, event)}
    end

    test "adds the preset's questions after the existing ones, and they can be saved", %{
      conn: conn,
      event: event
    } do
      {:ok, view, _html} = live(conn, ~p"/admin/events/#{event}/forms/new")

      render_change(view, "validate", %{
        "form" => %{
          "name" => "Dinner",
          "description" => "d",
          "description_sv" => "d",
          "questions" => %{"0" => %{"name" => "Nickname", "name_sv" => "Smeknamn"}},
          "questions_sort" => ["0"]
        }
      })

      presets = Tiki.Forms.Presets.list()
      for preset <- presets, do: view |> element("#add-preset-#{preset.id}") |> render_click()

      preset_questions = Enum.flat_map(presets, & &1.questions)
      assert question_names(view) == ["Nickname" | Enum.map(preset_questions, & &1["name"])]

      view |> form("#form-form") |> render_submit()
      assert_redirect(view, ~p"/admin/events/#{event}/forms")

      form = Enum.find(Tiki.Forms.list_forms_for_event(event.id), &(&1.name == "Dinner"))
      [_nickname | saved] = Tiki.Forms.get_form!(form.id).questions

      for {question, params} <- Enum.zip(saved, preset_questions) do
        assert question.name == params["name"]
        assert to_string(question.type) == params["type"]
        assert question.sensitive == (params["sensitive"] == "true")
        assert length(question.options) == map_size(params["options"] || %{})
      end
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

      response = Tiki.Repo.get_by!(Tiki.Forms.Response, form_id: form.id)
      assert Enum.any?(response.answers, &(&1.question_id == a.id))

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

  describe "archived options" do
    setup %{conn: conn, user: user} do
      options = for l <- ~w(a b c), do: %{label: l, label_sv: String.upcase(l)}

      %{id: form_id} =
        form_fixture(%{
          questions: [%{name: "Q", name_sv: "F", type: "multi_select", options: options}]
        })

      form = Tiki.Forms.get_form!(form_id)
      event = Tiki.Events.get_event!(form.event_id)
      %{form: form, event: event, conn: FormsLiveHelpers.as_team_admin(conn, user, event)}
    end

    defp option_labels(view) do
      view
      |> render()
      |> LazyHTML.from_fragment()
      |> LazyHTML.query(~s|input[name^="form[questions][0][options]"][name$="[label]"]|)
      |> LazyHTML.attribute("value")
    end

    test "removing a saved option archives it, hides it and keeps it through later saves", %{
      conn: conn,
      event: event,
      form: form
    } do
      [question] = form.questions
      [a, b, c] = question.options
      edit = ~p"/admin/events/#{event}/forms/#{form}/edit"

      {:ok, view, _html} = live(conn, edit)

      view
      |> form("#form-form")
      |> render_change(%{"form" => %{"questions" => %{"0" => %{"options_drop" => ["0"]}}}})

      assert option_labels(view) == ["b", "c"]

      view |> form("#form-form") |> render_submit()
      assert_redirect(view, ~p"/admin/events/#{event}/forms")

      %{options: options} = Tiki.Repo.get!(Question, question.id)

      assert [%{archived_at: %DateTime{} = archived_at} = archived] =
               Enum.filter(options, & &1.archived_at)

      assert archived.id == a.id
      assert MapSet.new(options, & &1.id) == MapSet.new([a.id, b.id, c.id])

      # Reopening hides it, and saving again (which doesn't post it) neither deletes nor re-archives it.
      {:ok, view, _html} = live(conn, edit)
      assert option_labels(view) == ["b", "c"]

      view |> form("#form-form") |> render_submit()
      assert_redirect(view, ~p"/admin/events/#{event}/forms")

      %{options: options} = Tiki.Repo.get!(Question, question.id)
      assert [%{archived_at: ^archived_at}] = Enum.filter(options, &(&1.id == a.id))
      assert Enum.count(options, &is_nil(&1.archived_at)) == 2
    end
  end

  describe "reordering questions" do
    setup %{conn: conn, user: user} do
      response =
        response_fixture(%{form: %{questions: [q("first"), q("second"), q("third")]}})

      form = Tiki.Forms.get_form!(response.form_id)
      event = Tiki.Events.get_event!(form.event_id)
      %{form: form, event: event, conn: FormsLiveHelpers.as_team_admin(conn, user, event)}
    end

    test "only offers moves that are possible", %{conn: conn, event: event, form: form} do
      {:ok, view, _html} = live(conn, ~p"/admin/events/#{event}/forms/#{form}/edit")

      assert has_element?(view, "#move-question-up-0[disabled]")
      assert has_element?(view, "#move-question-down-0:not([disabled])")
      assert has_element?(view, "#move-question-up-2:not([disabled])")
      assert has_element?(view, "#move-question-down-2[disabled]")
    end

    test "moving a question changes the order, and saving keeps it", %{
      conn: conn,
      event: event,
      form: form
    } do
      {:ok, view, _html} = live(conn, ~p"/admin/events/#{event}/forms/#{form}/edit")

      view
      |> form("#form-form")
      |> render_change(%{"form" => %{"questions_move" => "2:up"}})

      assert question_names(view) == ["first", "third", "second"]

      view
      |> form("#form-form")
      |> render_change(%{"form" => %{"questions_move" => "0:down"}})

      assert question_names(view) == ["third", "first", "second"]

      view |> form("#form-form") |> render_submit()
      assert_redirect(view, ~p"/admin/events/#{event}/forms")

      assert Enum.map(Tiki.Forms.get_form!(form.id).questions, & &1.name) ==
               ["third", "first", "second"]
    end

    test "an impossible move is ignored", %{conn: conn, event: event, form: form} do
      {:ok, view, _html} = live(conn, ~p"/admin/events/#{event}/forms/#{form}/edit")

      view
      |> form("#form-form")
      |> render_change(%{"form" => %{"questions_move" => "0:up"}})

      assert question_names(view) == ["first", "second", "third"]
    end
  end

  describe "translations" do
    alias Tiki.Support.TranslationsMock

    setup %{conn: conn, user: user} do
      response =
        response_fixture(%{form: %{questions: [q("first"), q("second"), q("third")]}})

      form = Tiki.Forms.get_form!(response.form_id)
      event = Tiki.Events.get_event!(form.event_id)
      %{form: form, event: event, conn: FormsLiveHelpers.as_team_admin(conn, user, event)}
    end

    defp input_value(view, name) do
      view
      |> render()
      |> LazyHTML.from_fragment()
      |> LazyHTML.query(~s|input[name="#{name}"]|)
      |> LazyHTML.attribute("value")
      |> List.first()
    end

    test "translates a question name", %{conn: conn, event: event, form: form} do
      {:ok, view, _html} = live(conn, ~p"/admin/events/#{event}/forms/#{form}/edit")

      view |> element("#translate-form_questions_1_name_sv") |> render_click()
      render_async(view)

      assert input_value(view, "form[questions][1][name_sv]") == "sv: second"
      assert input_value(view, "form[questions][0][name_sv]") == "first"
    end

    test "hides the translate buttons when translations are disabled", %{
      conn: conn,
      event: event,
      form: form
    } do
      TranslationsMock.disable()
      {:ok, view, _html} = live(conn, ~p"/admin/events/#{event}/forms/#{form}/edit")

      refute has_element?(view, "#translate-form_questions_1_name_sv")
    end

    test "shows the pending state and never writes a placeholder", %{
      conn: conn,
      event: event,
      form: form
    } do
      TranslationsMock.manual()
      {:ok, view, _html} = live(conn, ~p"/admin/events/#{event}/forms/#{form}/edit")

      view |> element("#translate-form_questions_1_name_sv") |> render_click()
      assert_receive {:translation_requested, task, "second"}

      assert has_element?(view, "#translate-form_questions_1_name_sv[disabled]")
      assert input_value(view, "form[questions][1][name_sv]") == "second"

      # saving while the translation is in flight stores what is in the field
      view |> form("#form-form") |> render_submit()
      assert_redirect(view, ~p"/admin/events/#{event}/forms")

      assert Enum.map(Tiki.Forms.get_form!(form.id).questions, & &1.name_sv) ==
               ["first", "second", "third"]

      TranslationsMock.reply(task, {:ok, "late"})
    end

    test "drops the result when the source text changed", %{conn: conn, event: event, form: form} do
      TranslationsMock.manual()
      {:ok, view, _html} = live(conn, ~p"/admin/events/#{event}/forms/#{form}/edit")

      view |> element("#translate-form_questions_1_name_sv") |> render_click()
      assert_receive {:translation_requested, task, "second"}

      view
      |> form("#form-form")
      |> render_change(%{"form" => %{"questions" => %{"1" => %{"name" => "changed"}}}})

      TranslationsMock.reply(task, {:ok, "andra"})
      render_async(view)

      assert input_value(view, "form[questions][1][name_sv]") == "second"
      refute has_element?(view, "#translate-form_questions_1_name_sv[disabled]")
    end

    test "drops the result when the question was removed", %{
      conn: conn,
      event: event,
      form: form
    } do
      TranslationsMock.manual()
      {:ok, view, _html} = live(conn, ~p"/admin/events/#{event}/forms/#{form}/edit")

      view |> element("#translate-form_questions_2_name_sv") |> render_click()
      assert_receive {:translation_requested, task, "third"}

      view |> form("#form-form") |> render_change(%{"form" => %{"questions_drop" => ["2"]}})

      TranslationsMock.reply(task, {:ok, "tredje"})
      render_async(view)

      assert question_names(view) == ["first", "second"]
      refute render(view) =~ "tredje"
    end

    test "drops the result when the question was moved", %{conn: conn, event: event, form: form} do
      TranslationsMock.manual()
      {:ok, view, _html} = live(conn, ~p"/admin/events/#{event}/forms/#{form}/edit")

      view |> element("#translate-form_questions_0_name_sv") |> render_click()
      assert_receive {:translation_requested, task, "first"}

      view
      |> form("#form-form")
      |> render_change(%{"form" => %{"questions_move" => "0:down"}})

      TranslationsMock.reply(task, {:ok, "forsta"})
      render_async(view)

      assert question_names(view) == ["second", "first", "third"]
      refute render(view) =~ "forsta"
    end

    test "shows an error under the field when the translation fails", %{
      conn: conn,
      event: event,
      form: form
    } do
      TranslationsMock.manual()
      {:ok, view, _html} = live(conn, ~p"/admin/events/#{event}/forms/#{form}/edit")

      view |> element("#translate-form_description_sv") |> render_click()
      assert_receive {:translation_requested, task, _}

      TranslationsMock.reply(task, {:error, "rate limited"})
      render_async(view)

      assert render(view) =~ "rate limited"
      refute has_element?(view, "#translate-form_description_sv[disabled]")
    end
  end
end
