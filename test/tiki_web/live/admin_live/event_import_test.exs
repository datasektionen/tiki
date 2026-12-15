defmodule TikiWeb.AdminLive.EventImportTest do
  use TikiWeb.ConnCase

  import Phoenix.LiveViewTest

  import Ecto.Query

  alias Tiki.Repo

  setup :register_and_log_in_user

  setup %{conn: conn, user: user} do
    team = Tiki.TeamsFixtures.team_fixture()

    %{
      team: team,
      conn: Plug.Test.init_test_session(conn, %{current_team_id: team.id}),
      user: user
    }
  end

  defp join_team(%{team: team, user: user}, role) do
    Repo.insert!(%Tiki.Teams.Membership{user_id: user.id, team_id: team.id, role: role})
  end

  defp spec do
    %{
      "version" => 1,
      "event" => %{
        "name" => "Reception party",
        "name_sv" => "Mottagningsfest",
        "description" => "Party",
        "description_sv" => "Fest",
        "start_time" => "2026-08-28T18:00:00+02:00",
        "location" => "Nymble"
      },
      "promo_codes" => %{"group-1" => %{"name" => "Group 1"}},
      "batches" => [
        %{
          "name" => "Group 1",
          "max_size" => 12,
          "ticket_types" => [
            %{
              "name" => "Alcohol",
              "name_sv" => "Alkohol",
              "description" => "A ticket",
              "description_sv" => "En biljett",
              "price" => 150,
              "restricted" => true,
              "promo_codes" => ["group-1"]
            }
          ]
        }
      ]
    }
  end

  defp submit(view, params) do
    view |> form("#import-form", %{"import" => params}) |> render_submit()
  end

  test "previews a spec, then creates the hidden event", %{conn: conn} = ctx do
    join_team(ctx, :admin)
    {:ok, view, _html} = live(conn, ~p"/admin/events/import")

    submit(view, %{"spec" => Jason.encode!(spec())})

    assert has_element?(view, "#import-preview", "Reception party")
    assert has_element?(view, "#item-batches-0-ticket_types-0", "Alcohol")
    assert has_element?(view, "#item-batches-0-ticket_types-0", "150 kr")
    refute Repo.get_by(Tiki.Events.Event, name: "Reception party")

    view |> element("#create-button") |> render_click()

    event = Repo.get_by!(Tiki.Events.Event, name: "Reception party")
    assert event.is_hidden
    assert_redirect(view, ~p"/admin/events/#{event}")
  end

  test "inspects ticket types, forms and promo codes", %{conn: conn} = ctx do
    join_team(ctx, :admin)
    {:ok, view, _html} = live(conn, ~p"/admin/events/import")

    spec =
      spec()
      |> put_in(["forms"], %{
        "default" => %{
          "name" => "Default",
          "questions" => [
            %{
              "type" => "select",
              "name" => "Food",
              "name_sv" => "Mat",
              "required" => true,
              "options" => [%{"label" => "Vegan", "label_sv" => "Vegansk"}]
            }
          ]
        }
      })
      |> put_in(["event", "default_form"], "default")
      |> put_in(["promo_codes", "group-1", "code"], "GROUPONE")

    submit(view, %{"spec" => Jason.encode!(spec)})

    view |> element("#item-batches-0-ticket_types-0") |> render_click()
    assert has_element?(view, "#import-detail", "En biljett")
    assert has_element?(view, "#import-detail", "150 kr")
    assert has_element?(view, "#import-detail code", "GROUPONE")

    # The form a ticket type uses, and which ticket types use a form.
    view |> element("#import-detail button", "Event default form") |> render_click()
    assert has_element?(view, "#import-detail", "Vegansk")
    assert has_element?(view, "#import-detail", "Alcohol")

    assert has_element?(view, "#import-promo-codes", "Group 1")
    assert has_element?(view, "#import-promo-codes", "GROUPONE")
  end

  test "follows event.default_form, not a form key", %{conn: conn} = ctx do
    join_team(ctx, :admin)
    {:ok, view, _html} = live(conn, ~p"/admin/events/import")

    # A form keyed "default" that the event doesn't name is an ordinary form.
    spec =
      spec()
      |> put_in(["forms"], %{
        "default" => %{"name" => "Plain", "description" => "Plain form"},
        "main" => %{"name" => "Main", "description" => "Main form"}
      })
      |> put_in(["event", "default_form"], "main")
      |> put_in(["batches", Access.at(0), "ticket_types", Access.at(0), "form"], "default")

    submit(view, %{"spec" => Jason.encode!(spec)})

    # The ticket type's form differs from the event default, so it is badged.
    assert has_element?(view, "#item-batches-0-ticket_types-0", "Plain")
    assert has_element?(view, "#item-forms-main", "Default")
    refute has_element?(view, "#item-forms-default", "Default")

    # Without event.default_form, a ticket type without a form gets the
    # standard form created with the event, which is not in the spec.
    spec = spec() |> put_in(["forms"], %{"default" => %{"name" => "Plain", "description" => "-"}})
    submit(view, %{"spec" => Jason.encode!(spec)})

    view |> element("#item-batches-0-ticket_types-0") |> render_click()
    assert has_element?(view, "#import-detail", "the standard form created with the event")
    refute has_element?(view, "#import-detail button", "Event default form")
  end

  test "shows bilingual values in the current language first", %{conn: conn} = ctx do
    join_team(ctx, :admin)
    ctx.user |> Ecto.Changeset.change(locale: "sv") |> Repo.update!()
    {:ok, view, _html} = live(conn, ~p"/admin/events/import")

    submit(view, %{"spec" => Jason.encode!(spec())})

    assert view |> element("#item-batches-0-ticket_types-0") |> render() =~ "Alkohol"
    refute view |> element("#item-batches-0-ticket_types-0") |> render() =~ "Alcohol"
    assert view |> element("#import-preview h2", "Mottagningsfest") |> has_element?()

    view |> element("#item-batches-0-ticket_types-0") |> render_click()
    assert view |> element("#import-detail h2") |> render() =~ "Alkohol"
    # The other language is still shown, after the current one.
    assert view |> element("#import-detail") |> render() =~ "Alcohol"
  end

  test "shows errors with their paths and creates nothing", %{conn: conn} = ctx do
    join_team(ctx, :admin)
    {:ok, view, _html} = live(conn, ~p"/admin/events/import")

    spec = put_in(spec(), ["batches", Access.at(0), "max_size"], "many")
    submit(view, %{"spec" => Jason.encode!(spec)})

    assert has_element?(view, "#import-errors", "batches[0].max_size")
    refute has_element?(view, "#import-preview")

    submit(view, %{"spec" => "{"})
    assert has_element?(view, "#import-errors", "is not valid JSON")
  end

  test "translates warnings and errors", %{conn: conn} = ctx do
    join_team(ctx, :admin)
    ctx.user |> Ecto.Changeset.change(locale: "sv") |> Repo.update!()
    {:ok, view, _html} = live(conn, ~p"/admin/events/import")

    spec = put_in(spec(), ["event", "start_time"], "2026-11-20T18:00:00+02:00")
    submit(view, %{"spec" => Jason.encode!(spec)})
    assert has_element?(view, "#import-warnings", "Menade du +01:00?")

    spec = put_in(spec(), ["batches", Access.at(0), "colour"], "red")
    submit(view, %{"spec" => Jason.encode!(spec)})
    assert has_element?(view, "#import-errors", "Är inte ett känt fält")
  end

  test "editing the spec clears the preview", %{conn: conn} = ctx do
    join_team(ctx, :admin)
    {:ok, view, _html} = live(conn, ~p"/admin/events/import")

    submit(view, %{"spec" => Jason.encode!(spec())})
    assert has_element?(view, "#import-preview")

    view |> form("#import-form", %{"import" => %{"spec" => "{}"}}) |> render_change()
    refute has_element?(view, "#import-preview")
  end

  test "reads an uploaded .json file into the spec", %{conn: conn} = ctx do
    join_team(ctx, :admin)
    {:ok, view, _html} = live(conn, ~p"/admin/events/import")

    json = Jason.encode!(spec())

    file =
      file_input(view, "#import-form", :spec_file, [
        %{name: "party.tiki.json", content: json, type: "application/json"}
      ])

    render_upload(file, "party.tiki.json")

    assert view |> element("#import_spec") |> render() =~ "Reception party"
  end

  test "asks for a new preview when create arrives after an edit", %{conn: conn} = ctx do
    join_team(ctx, :admin)
    {:ok, view, _html} = live(conn, ~p"/admin/events/import")

    submit(view, %{"spec" => Jason.encode!(spec())})
    # The edit is handled before the click, which the client sent with the preview shown.
    view |> form("#import-form", %{"import" => %{"spec" => "{}"}}) |> render_change()
    render_hook(view, "create", %{})

    assert render(view) =~ "Preview the spec again before creating it."
    refute Repo.get_by(Tiki.Events.Event, name: "Reception party")
  end

  test "rejects an uploaded file that isn't UTF-8", %{conn: conn} = ctx do
    join_team(ctx, :admin)
    {:ok, view, _html} = live(conn, ~p"/admin/events/import")

    file =
      file_input(view, "#import-form", :spec_file, [
        %{
          name: "party.tiki.json",
          content: ~s({"name": "V\xE4lkommen"}),
          type: "application/json"
        }
      ])

    render_upload(file, "party.tiki.json")

    assert has_element?(view, "#import-errors", "is not UTF-8 encoded text")
  end

  test "shows a stored image through imgproxy, never as a link", %{conn: conn} = ctx do
    join_team(ctx, :admin)
    {:ok, view, _html} = live(conn, ~p"/admin/events/import")

    for {image_url, shown?} <- [{"uploads/abc", true}, {"javascript:alert(1)", false}] do
      submit(view, %{"spec" => Jason.encode!(put_in(spec(), ["event", "image_url"], image_url))})
      render_hook(view, "select", %{"path" => "event"})

      assert has_element?(view, "#import-detail img") == shown?
      refute has_element?(view, "#import-detail a[href*='#{image_url}']")
    end
  end

  test "duplicates an event, moved to a new start date", %{conn: conn} = ctx do
    join_team(ctx, :admin)
    scope = ctx.user |> Tiki.Accounts.Scope.for_user() |> Tiki.Accounts.Scope.put_team(ctx.team)

    {:ok, source} =
      Tiki.EventSpecs.create_event(scope, put_in(spec(), ["event", "name"], "Gasque"))

    {:ok, view, html} = live(conn, ~p"/admin/events/#{source}/duplicate")
    assert html =~ "Duplicate Gasque"

    view
    |> form("#import-form", %{"import" => %{"start_date" => "2027-08-27"}})
    |> render_submit()

    assert has_element?(view, "#import-preview", "2027-08-27 18:00")
    assert has_element?(view, "#item-batches-0-ticket_types-0", "Alcohol")

    view |> element("#create-button") |> render_click()

    copy =
      Repo.one!(from e in Tiki.Events.Event, where: e.name == "Gasque" and e.id != ^source.id)

    assert copy.is_hidden
    assert copy.team_id == ctx.team.id

    assert DateTime.to_date(DateTime.shift_zone!(copy.start_time, "Europe/Stockholm")) ==
             ~D[2027-08-27]
  end

  test "can't duplicate an event the user can't manage", %{conn: conn} = ctx do
    join_team(ctx, :admin)
    other = Tiki.EventsFixtures.event_fixture()

    assert {:error, {:redirect, %{to: "/admin/events"}}} =
             live(conn, ~p"/admin/events/#{other}/duplicate")
  end

  test "requires permission to create events in the team", %{conn: conn} = ctx do
    join_team(ctx, :member)

    assert {:error, {:redirect, %{to: "/admin/events"}}} = live(conn, ~p"/admin/events/import")
  end
end
