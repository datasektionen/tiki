defmodule TikiWeb.OrderLive.AttendeesTest do
  use TikiWeb.ConnCase

  import Phoenix.LiveViewTest
  import Tiki.FormsFixtures

  defp q(name, opts \\ []),
    do: Map.merge(%{name: name, name_sv: name, type: "text"}, Map.new(opts))

  defp sorted_tickets(order), do: Enum.sort_by(order.tickets, & &1.id)

  defp answers(index, value), do: %{"#{index}" => %{values: List.wrap(value)}}

  defp submit(view, response) do
    view |> form("#attendee-form", form_response: response) |> render_submit()
  end

  defp fill_in(view, name, email, answers \\ %{}) do
    submit(view, %{attendee_name: name, attendee_email: email, answers: answers})
  end

  defp rendered_question_ids(view) do
    view
    |> render()
    |> LazyHTML.from_fragment()
    |> LazyHTML.query(~s|#attendee-form input[name$="[question_id]"]|)
    |> LazyHTML.attribute("value")
  end

  defp attendees_path(ticket, query \\ %{}),
    do: ~p"/orders/#{ticket.order_id}/attendees?#{Map.put(query, :ticket, ticket.id)}"

  describe "after checkout" do
    test "opens the first ticket pre-filled with the buyer", %{conn: conn} do
      {order, _form} = paid_order_fixture([q("Song")], 2)
      [first, second] = sorted_tickets(order)

      {:ok, view, _html} = live(conn, ~p"/orders/#{order.id}/attendees?from=checkout")

      assert has_element?(view, "#attendees-paid")
      assert has_element?(view, "#attendee-#{first.id} #attendee-form")
      refute has_element?(view, "#attendee-#{second.id} #attendee-form")

      assert has_element?(
               view,
               ~s|#attendee-form input[name="form_response[attendee_name]"][value="Buyer Person"]|
             )

      assert has_element?(view, "#attendees-skip")
      assert has_element?(view, "#attendees-progress")
    end

    test "saving opens the next ticket, empty, and the last one says Save", %{conn: conn} do
      {order, _form} = paid_order_fixture([], 2)
      [first, second] = sorted_tickets(order)

      {:ok, view, _html} = live(conn, ~p"/orders/#{order.id}/attendees?from=checkout")
      fill_in(view, "Buyer Person", "buyer@example.com")

      assert has_element?(view, "#attendee-edit-#{first.id}")
      assert has_element?(view, "#attendee-#{second.id} #attendee-form")
      assert has_element?(view, "#attendee-save", "Save")
      refute has_element?(view, "#attendee-save", "continue")

      refute has_element?(
               view,
               ~s|#attendee-form input[name="form_response[attendee_name]"][value="Buyer Person"]|
             )

      fill_in(view, "Friend", "friend@example.com")

      assert has_element?(view, "#attendees-done")
      assert has_element?(view, "#attendees-view-order")
      refute has_element?(view, "#attendee-form")

      names =
        Tiki.Repo.all(Tiki.Forms.Response)
        |> Enum.filter(&(&1.ticket_id in [first.id, second.id]))
        |> Enum.map(& &1.attendee_name)
        |> Enum.sort()

      assert names == ["Buyer Person", "Friend"]
    end

    test "goes to the attendees step when a ticket has no details", %{conn: conn} do
      {order, _form} = paid_order_fixture([], 2)

      assert {:error, {:live_redirect, %{to: to}}} =
               live(conn, ~p"/events/#{order.event_id}/purchase/#{order.id}")

      assert to == ~p"/orders/#{order.id}/attendees?from=checkout"
    end

    test "a single ticket whose form has only optional questions still goes to the attendees step",
         %{conn: conn} do
      {order, _form} = paid_order_fixture([%{name: "Diet", name_sv: "Kost", type: "text"}], 1)
      Tiki.Orders.confirm_order(order)

      assert {:error, {:live_redirect, %{to: to}}} =
               live(conn, ~p"/events/#{order.event_id}/purchase/#{order.id}")

      assert to == ~p"/orders/#{order.id}/attendees?from=checkout"
    end

    test "goes to the order when every ticket has details", %{conn: conn} do
      {order, _form} = paid_order_fixture([], 1)
      Tiki.Forms.autofill_response(order)

      assert {:error, {:live_redirect, %{to: to}}} =
               live(conn, ~p"/events/#{order.event_id}/purchase/#{order.id}")

      assert to == ~p"/orders/#{order.id}"
    end
  end

  describe "coming back later" do
    test "opens the requested ticket and goes back to return_to", %{conn: conn} do
      {order, _form} = paid_order_fixture([], 2)
      [_first, second] = sorted_tickets(order)

      {:ok, view, _html} =
        live(conn, attendees_path(second, %{return_to: "/tickets/#{second.id}"}))

      refute has_element?(view, "#attendees-paid")
      refute has_element?(view, "#attendees-skip")
      assert has_element?(view, "#attendee-#{second.id} #attendee-form")
      assert has_element?(view, ~s|a[href="/tickets/#{second.id}"]|, "Back")
      refute has_element?(view, "#attendees-back")
    end

    test "ignores a return_to that leaves the site", %{conn: conn} do
      {order, _form} = paid_order_fixture([], 1)
      [ticket] = order.tickets

      {:ok, _} = Tiki.Forms.save_response(ticket, response_params())

      {:ok, view, _html} =
        live(conn, ~p"/orders/#{order.id}/attendees?#{%{return_to: "//evil.example"}}")

      refute has_element?(view, "#attendee-form")
      assert has_element?(view, ~s|a[href="/orders/#{order.id}"] #attendees-back|)
    end

    test "shows saved answers and can edit them", %{conn: conn} do
      {order, form} = paid_order_fixture([q("Allergies")], 1)
      [ticket] = order.tickets
      [allergies] = form.questions

      {:ok, _} =
        Tiki.Forms.save_response(ticket, response_params(%{allergies.id => "Nuts"}))

      {:ok, view, _html} = live(conn, ~p"/orders/#{order.id}/attendees")

      refute has_element?(view, "#attendee-form")
      assert has_element?(view, "#attendee-#{ticket.id} dd", "Nuts")

      view |> element("#attendee-edit-#{ticket.id}") |> render_click()

      assert has_element?(
               view,
               ~s|#attendee-form input[name="form_response[attendee_name]"][value="Test Attendee"]|
             )

      assert has_element?(view, ~s|#question-#{allergies.id} input[value="Nuts"]|)

      submit(view, %{answers: answers(0, "Shellfish")})

      assert has_element?(view, "#attendee-#{ticket.id} dd", "Shellfish")
      assert render(view) =~ "Saved"
    end
  end

  describe "the form" do
    test "shows the organizer's form description", %{conn: conn} do
      {order, form} = paid_order_fixture([], 1)

      {:ok, view, _html} = live(conn, ~p"/orders/#{order.id}/attendees")

      assert has_element?(view, "#attendee-form-description", form.description)
    end

    test "shows only active questions, in position order", %{conn: conn} do
      {order, form} = paid_order_fixture([q("c"), q("a"), q("gone"), q("b")], 1)
      [c, a, gone, b] = form.questions
      archive_question!(gone)

      {:ok, view, _html} = live(conn, ~p"/orders/#{order.id}/attendees")

      assert rendered_question_ids(view) == for(question <- [c, a, b], do: "#{question.id}")
      refute has_element?(view, "#question-#{gone.id}")
    end

    test "can be submitted when an archived question was required", %{conn: conn} do
      {order, form} = paid_order_fixture([q("old", required: true), q("current")], 1)
      [ticket] = order.tickets
      [old, current] = form.questions
      archive_question!(old)

      {:ok, view, _html} = live(conn, ~p"/orders/#{order.id}/attendees")
      submit(view, %{attendee_name: "Kim", answers: answers(0, "hello")})

      response = Tiki.Repo.get_by!(Tiki.Forms.Response, ticket_id: ticket.id)
      assert [%{question_id: id, values: ["hello"]}] = response.answers
      assert id == current.id
    end

    test "shows validation errors, keeps the ticket open and does not save", %{conn: conn} do
      {order, form} = paid_order_fixture([q("Song", required: true)], 1)
      [ticket] = order.tickets
      [song] = form.questions

      {:ok, view, _html} = live(conn, ~p"/orders/#{order.id}/attendees")
      fill_in(view, "Buyer Person", "buyer@example.com", answers(0, ""))

      assert has_element?(view, "#attendee-#{ticket.id} #attendee-form")
      assert has_element?(view, "#question-#{song.id} p")
      refute Tiki.Repo.get_by(Tiki.Forms.Response, ticket_id: ticket.id)
    end

    test "a required select has a blank prompt and rejects it", %{conn: conn} do
      {order, form} =
        paid_order_fixture(
          [
            q("pick",
              type: "select",
              required: true,
              options: [%{label: "Yes", label_sv: "Ja"}, %{label: "No", label_sv: "Nej"}]
            )
          ],
          1
        )

      [ticket] = order.tickets
      [pick] = form.questions

      {:ok, view, _html} = live(conn, ~p"/orders/#{order.id}/attendees")

      assert has_element?(view, ~s|#question-#{pick.id} select option[value=""]|)

      submit(view, %{answers: answers(0, "")})

      assert has_element?(view, "#question-#{pick.id} p")
      refute Tiki.Repo.get_by(Tiki.Forms.Response, ticket_id: ticket.id)
    end

    test "a required checkbox must be ticked", %{conn: conn} do
      {order, form} = paid_order_fixture([q("I agree", type: "checkbox", required: true)], 1)
      [ticket] = order.tickets
      [agree] = form.questions

      {:ok, view, _html} = live(conn, ~p"/orders/#{order.id}/attendees")

      assert has_element?(view, ~s|#question-#{agree.id} input[type="checkbox"][value="true"]|)

      submit(view, %{answers: answers(0, "")})
      assert has_element?(view, "#question-#{agree.id} p")
      refute Tiki.Repo.get_by(Tiki.Forms.Response, ticket_id: ticket.id)

      submit(view, %{answers: answers(0, "true")})

      assert %{answers: [%{values: ["true"]}]} =
               Tiki.Repo.get_by(Tiki.Forms.Response, ticket_id: ticket.id)
    end

    test "a sensitive question shows its purpose and needs consent", %{conn: conn} do
      {order, form} =
        paid_order_fixture(
          [
            q("Allergies",
              sensitive: true,
              purpose: "So the caterer can cook safely",
              purpose_sv: "Så att cateringen kan laga säker mat"
            )
          ],
          1
        )

      [ticket] = order.tickets
      [allergies] = form.questions

      {:ok, view, _html} = live(conn, ~p"/orders/#{order.id}/attendees")

      assert has_element?(
               view,
               "#question-#{allergies.id}-purpose",
               "So the caterer can cook safely"
             )

      fill_in(view, "Anna", "anna@example.com", answers(0, "Nuts"))
      assert has_element?(view, "#sensitive-consent p")
      refute Tiki.Repo.get_by(Tiki.Forms.Response, ticket_id: ticket.id)

      submit(view, %{
        attendee_name: "Anna",
        attendee_email: "anna@example.com",
        answers: answers(0, "Nuts"),
        sensitive_consent: "true"
      })

      assert %{answers: [%{values: ["Nuts"]}], sensitive_consent_at: %DateTime{}} =
               Tiki.Repo.get_by(Tiki.Forms.Response, ticket_id: ticket.id)
    end

    test "a form without sensitive questions has no consent checkbox", %{conn: conn} do
      {order, _form} = paid_order_fixture([q("Nickname")], 1)

      {:ok, view, _html} = live(conn, ~p"/orders/#{order.id}/attendees")

      refute has_element?(view, ~s|input[name="form_response[sensitive_consent]"]|)
    end

    test "the privacy notice has the anonymisation date and who to contact", %{conn: conn} do
      {order, _form} = paid_order_fixture([q("Nickname")], 1)
      event = Tiki.Events.get_event!(order.event_id) |> Tiki.Repo.preload(:team)

      event.team
      |> Ecto.Changeset.change(contact_email: "party@datasektionen.se")
      |> Tiki.Repo.update!()

      {:ok, view, _html} = live(conn, ~p"/orders/#{order.id}/attendees")

      date =
        TikiWeb.LiveHelpers.date_to_string(Tiki.Forms.anonymization_date(event))

      assert has_element?(view, "#privacy-notice", date)
      assert has_element?(view, "#privacy-notice", "party@datasektionen.se")
      assert has_element?(view, "#privacy-notice", "drek@datasektionen.se")

      assert has_element?(
               view,
               ~s|#privacy-notice a[href="https://styrdokument.datasektionen.se/pm/pm_informationshantering"]|
             )
    end

    test "a multi select with \"Other\" saves the free text", %{conn: conn} do
      {order, form} =
        paid_order_fixture(
          [
            q("Diet",
              type: "multi_select",
              allow_other: true,
              options: [%{label: "Vegan", label_sv: "Vegan"}]
            )
          ],
          1
        )

      [ticket] = order.tickets
      [diet] = form.questions
      [vegan] = diet.options

      {:ok, view, _html} = live(conn, ~p"/orders/#{order.id}/attendees")

      assert has_element?(view, ~s|#question-#{diet.id} input[type="text"][id$="_other"]|)

      submit(view, %{answers: answers(0, [vegan.id, "Kosher"])})

      assert %{answers: [%{values: values}]} =
               Tiki.Repo.get_by(Tiki.Forms.Response, ticket_id: ticket.id)

      assert values == [vegan.id, "Kosher"]
      assert has_element?(view, "#attendee-#{ticket.id} dd", "Kosher")
    end

    test "a select with \"Other\" is shown as radio buttons and saves the free text", %{
      conn: conn
    } do
      {order, form} =
        paid_order_fixture(
          [
            q("Size",
              type: "select",
              allow_other: true,
              options: [%{label: "S", label_sv: "S"}, %{label: "M", label_sv: "M"}]
            )
          ],
          1
        )

      [ticket] = order.tickets
      [size] = form.questions

      {:ok, view, _html} = live(conn, ~p"/orders/#{order.id}/attendees")

      refute has_element?(view, "#question-#{size.id} select")
      assert has_element?(view, ~s|#question-#{size.id} input[type="radio"][data-other-toggle]|)

      submit(view, %{answers: answers(0, ["", "XXL"])})

      assert %{answers: [%{values: ["XXL"]}]} =
               Tiki.Repo.get_by(Tiki.Forms.Response, ticket_id: ticket.id)
    end

    test "an archived option is hidden, is not taken for \"Other\" text, and keeps its label",
         %{conn: conn} do
      {order, form} =
        paid_order_fixture(
          [
            q("Diet",
              type: "multi_select",
              allow_other: true,
              options: [%{label: "Vegan", label_sv: "Vegan"}, %{label: "Meat", label_sv: "Kött"}]
            )
          ],
          1
        )

      [ticket] = order.tickets
      [diet] = form.questions
      [vegan, meat] = diet.options

      {:ok, _} =
        Tiki.Forms.save_response(ticket, response_params(%{diet.id => [vegan.id, meat.id]}))

      archive_option!(diet, vegan.id)

      {:ok, view, _html} = live(conn, ~p"/orders/#{order.id}/attendees")

      # The saved answer still shows the archived option's label.
      assert has_element?(view, "#attendee-#{ticket.id} dd", "Vegan")

      view |> element("#attendee-edit-#{ticket.id}") |> render_click()

      refute has_element?(view, ~s|#question-#{diet.id} input[value="#{vegan.id}"]|)

      assert has_element?(
               view,
               ~s|#question-#{diet.id} input[type="checkbox"][value="#{meat.id}"][checked]|
             )

      refute has_element?(
               view,
               ~s|#question-#{diet.id} input[data-other-text][value]:not([value=""])|
             )
    end

    test "editing keeps saved \"Other\" answers when another field changes", %{conn: conn} do
      {order, form} =
        paid_order_fixture(
          [
            q("Size",
              type: "select",
              allow_other: true,
              options: [%{label: "S", label_sv: "S"}]
            ),
            q("Diet",
              type: "multi_select",
              allow_other: true,
              options: [%{label: "Vegan", label_sv: "Vegan"}]
            )
          ],
          1
        )

      [ticket] = order.tickets
      [size, diet] = form.questions
      [vegan] = diet.options

      {:ok, _} =
        Tiki.Forms.save_response(
          ticket,
          response_params(%{size.id => "XXL", diet.id => [vegan.id, "Halal"]})
        )

      {:ok, view, _html} = live(conn, ~p"/orders/#{order.id}/attendees")
      view |> element("#attendee-edit-#{ticket.id}") |> render_click()

      # What the browser posts: the hidden inputs and toggles add "" values.
      # Unticking Vegan changes one answer, so every answer's field is then
      # built from the raw params, including the unchanged size answer.
      render_change(view, "validate", %{
        "form_response" => %{
          "attendee_name" => "Someone Else",
          "attendee_email" => "attendee@example.com",
          "answers" => %{
            "0" => %{"question_id" => "#{size.id}", "values" => ["", "", "XXL"]},
            "1" => %{"question_id" => "#{diet.id}", "values" => ["", "", "Halal"]}
          }
        }
      })

      assert has_element?(view, ~s|#question-#{size.id} input[data-other-text][value="XXL"]|)
      assert has_element?(view, ~s|#question-#{diet.id} input[data-other-text][value="Halal"]|)
    end

    test "ignores tickets from other orders", %{conn: conn} do
      {order, _form} = paid_order_fixture([], 1)
      {other, _form} = paid_order_fixture([], 1)
      [other_ticket] = other.tickets

      {:ok, view, _html} = live(conn, ~p"/orders/#{order.id}/attendees")
      render_click(view, "open", %{"id" => other_ticket.id})

      refute has_element?(view, "#attendee-#{other_ticket.id}")
    end
  end

  describe "links" do
    test "the old form URL redirects to the ticket on the attendees page", %{conn: conn} do
      {order, _form} = paid_order_fixture([], 1)
      [ticket] = order.tickets

      conn = get(conn, ~p"/tickets/#{ticket.id}/form?return_to=/tickets/#{ticket.id}")

      assert redirected_to(conn) ==
               attendees_path(ticket, %{return_to: "/tickets/#{ticket.id}"})
    end

    test "the order page links to the attendees page", %{conn: conn} do
      {order, _form} = paid_order_fixture([], 2)
      [first | _] = sorted_tickets(order)

      {:ok, view, _html} = live(conn, ~p"/orders/#{order.id}")

      assert has_element?(view, "#missing-details-banner", "2 tickets")
      assert has_element?(view, ~s|a[href="/orders/#{order.id}/attendees"]|)
      assert has_element?(view, ~s|a[href="#{attendees_path(first)}"]|)
    end

    test "no longer asks for details once the event's answers are anonymised", %{conn: conn} do
      {order, _form} = paid_order_fixture([q("Song", required: true)], 1)
      [ticket] = order.tickets

      Tiki.Events.get_event!(order.event_id)
      |> Ecto.Changeset.change(start_time: ~U[2024-01-01 18:00:00Z], end_time: nil)
      |> Tiki.Repo.update!()
      |> Tiki.Forms.anonymize_responses()

      {:ok, view, _html} = live(conn, ~p"/orders/#{order.id}")
      refute has_element?(view, "#missing-details-banner")
      refute has_element?(view, "#ticket-details-prompt-#{ticket.id}")
      assert has_element?(view, "#ticket-answers-anonymized-#{ticket.id}")

      assert {:error, {:live_redirect, %{to: to}}} = live(conn, ~p"/orders/#{order.id}/attendees")
      assert to == ~p"/orders/#{order.id}"

      {:ok, view, _html} = live(conn, ~p"/tickets/#{ticket.id}")
      refute has_element?(view, "#ticket-information-missing")
      refute has_element?(view, "#ticket-edit-details")
      assert has_element?(view, "#ticket-answers-anonymized")
    end

    test "a ticket without details shows the ticket with a link to fill them in", %{conn: conn} do
      {order, _form} = paid_order_fixture([q("Song", required: true)], 1)
      [ticket] = order.tickets

      {:ok, view, _html} = live(conn, ~p"/tickets/#{ticket.id}")

      assert has_element?(view, "#ticket-information-missing")
      refute has_element?(view, "#ticket-information")

      assert has_element?(
               view,
               ~s|a[href="#{attendees_path(ticket, %{return_to: "/tickets/#{ticket.id}"})}"] #ticket-edit-details|
             )
    end

    test "the ticket page's edit link comes back to the ticket", %{conn: conn} do
      {order, _form} = paid_order_fixture([], 1)
      [ticket] = order.tickets
      {:ok, _} = Tiki.Forms.save_response(ticket, response_params())

      {:ok, view, _html} = live(conn, ~p"/tickets/#{ticket.id}")

      assert has_element?(
               view,
               ~s|a[href="#{attendees_path(ticket, %{return_to: "/tickets/#{ticket.id}"})}"]|
             )
    end
  end
end
