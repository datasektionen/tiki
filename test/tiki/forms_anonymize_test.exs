defmodule Tiki.FormsAnonymizeTest do
  use Tiki.DataCase

  import Tiki.FormsFixtures

  alias Tiki.Forms
  alias Tiki.Forms.Response

  defp q(name, opts) do
    Map.merge(%{name: name, name_sv: name, type: "text"}, Map.new(opts))
  end

  defp sensitive(opts), do: Keyword.merge([sensitive: true, purpose: "p", purpose_sv: "p"], opts)

  # A paid order with two tickets, both answered, for an event that ended long ago.
  defp answered_event do
    {order, form} =
      paid_order_fixture(
        [
          q("Nickname", []),
          q("Contact", type: "email"),
          q("Allergies", sensitive([])),
          q(
            "Diet",
            sensitive(
              type: "multi_select",
              allow_other: true,
              options: [%{label: "Vegan", label_sv: "Vegansk"}]
            )
          ),
          q("Photos ok", type: "checkbox")
        ],
        2
      )

    [nickname, contact, allergies, diet, photos] = form.questions
    [vegan] = diet.options

    for {ticket, name} <- Enum.zip(order.tickets, ["Anna", "Erik"]) do
      {:ok, _} =
        Forms.save_response(
          ticket,
          response_params(
            %{
              nickname.id => name,
              contact.id => "#{name}@example.com",
              allergies.id => "Nuts",
              diet.id => [vegan.id, "No pork"],
              photos.id => "true"
            },
            %{"sensitive_consent" => "true"}
          )
        )
    end

    event =
      Tiki.Events.get_event!(form.event_id)
      |> Ecto.Changeset.change(start_time: ~U[2024-01-01 18:00:00Z], end_time: nil)
      |> Repo.update!()

    %{event: event, form: form, order: order, vegan: vegan}
  end

  describe "anonymize_responses/1" do
    test "unlinks responses and keeps only answers that can't identify anyone" do
      %{event: event, form: form, order: order, vegan: vegan} = answered_event()
      [nickname, _contact, _allergies, diet, photos] = form.questions
      old_ids = Repo.all(from r in Response, select: r.id)

      assert {:ok, 2} = Forms.anonymize_responses(event)

      responses = Repo.all(from r in Response, where: r.form_id == ^form.id)
      assert length(responses) == 2

      for response <- responses do
        assert %{ticket_id: nil, attendee_name: nil, attendee_email: nil} = response
        assert %{sensitive_consent_at: nil, anonymized_at: %DateTime{}} = response
        refute response.id in old_ids

        # Kept: non-sensitive answers and sensitive choices. Deleted: the email
        # answer, sensitive free text and the "Other" text.
        assert Map.new(response.answers, &{&1.question_id, &1.values}) |> Map.delete(nickname.id) ==
                 %{diet.id => [vegan.id], photos.id => ["true"]}
      end

      assert responses |> Enum.map(&answer(&1, nickname.id)) |> Enum.sort() == [
               ["Anna"],
               ["Erik"]
             ]

      # Orders and tickets are kept for bookkeeping.
      assert %{tickets: [_, _], status: :paid} = Tiki.Orders.get_order!(order.id)
    end

    test "does nothing the second time" do
      %{event: event} = answered_event()

      assert {:ok, 2} = Forms.anonymize_responses(event)
      assert {:ok, 0} = Forms.anonymize_responses(event)
    end

    test "the summary still counts the kept answers" do
      %{event: event, form: form} = answered_event()
      [nickname, _, _, diet, _] = form.questions

      {:ok, _} = Forms.anonymize_responses(event)

      summary = Forms.list_responses!(form.id) |> Forms.summarize()
      assert summary[diet.id] == [{"Vegan", 2}]
      assert Enum.sort(summary[nickname.id]) == [{"Anna", 1}, {"Erik", 1}]
    end

    test "the export has the answers without order details and no non-answered list" do
      %{event: event, form: form} = answered_event()
      {:ok, _} = Forms.anonymize_responses(event)
      event = Tiki.Events.get_event!(event.id)

      scope = manager_scope(event)
      {:ok, {_name, zip}} = Forms.export_event_forms(scope, event)
      {:ok, files} = :zip.unzip(zip, [:memory])

      names = Enum.map(files, fn {name, _} -> to_string(name) end)
      refute "non-answered.csv" in names

      {_name, csv} = Enum.find(files, fn {name, _} -> to_string(name) =~ "#{form.id}-" end)

      [_header | rows] = String.split(csv, "\n", trim: true)
      assert length(rows) == 2
      assert Enum.all?(rows, &String.starts_with?(&1, ",,,,,,"))
    end
  end

  describe "events_to_anonymize/0 and the worker" do
    test "finds ended events with responses that aren't anonymised yet" do
      %{event: event} = answered_event()
      %{event: other} = answered_event()

      other
      |> Ecto.Changeset.change(start_time: DateTime.add(DateTime.utc_now(:second), 1, :day))
      |> Repo.update!()

      assert Enum.map(Forms.events_to_anonymize(), & &1.id) == [event.id]

      {:ok, _} = Forms.anonymize_responses(event)
      assert Forms.events_to_anonymize() == []
    end

    test "finds ended events without responses that aren't marked yet" do
      event =
        Tiki.EventsFixtures.event_fixture()
        |> Ecto.Changeset.change(start_time: ~U[2024-01-01 18:00:00Z], end_time: nil)
        |> Repo.update!()

      assert event.id in Enum.map(Forms.events_to_anonymize(), & &1.id)

      assert {:ok, 0} = Forms.anonymize_responses(event)
      assert Forms.anonymized?(Tiki.Events.get_event!(event.id))
      refute event.id in Enum.map(Forms.events_to_anonymize(), & &1.id)
    end

    test "the worker anonymises every event that is due" do
      %{form: form} = answered_event()

      assert :ok = perform_job(Tiki.Workers.AnonymizeFormsWorker, %{})

      assert Repo.all(
               from r in Response, where: r.form_id == ^form.id and is_nil(r.anonymized_at)
             ) ==
               []
    end
  end

  defp answer(response, question_id) do
    Enum.find_value(response.answers, &(&1.question_id == question_id && &1.values))
  end
end
