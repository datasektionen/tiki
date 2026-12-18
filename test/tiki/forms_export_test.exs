defmodule Tiki.FormsExportTest do
  @moduledoc "The content of the form answers export (one CSV per form, plus tickets without details)."
  use Tiki.DataCase

  import Tiki.FormsFixtures

  alias Tiki.Forms

  defp export(event_id) do
    event = Tiki.Events.get_event!(event_id)
    {:ok, {_name, zip}} = Forms.export_event_forms(manager_scope(event), event)
    {:ok, files} = :zip.extract(zip, [:memory])

    Map.new(files, fn {name, csv} ->
      {List.to_string(name), NimbleCSV.RFC4180.parse_string(csv, skip_headers: false)}
    end)
  end

  defp responses_csv(files, form) do
    Enum.find_value(files, fn {name, rows} ->
      String.starts_with?(name, "#{form.id}-") && rows
    end)
  end

  setup do
    {ticket, form} =
      ticket_with_form_fixture([
        %{name: "Diet", name_sv: "Kost", type: "text"},
        %{
          name: "Size",
          name_sv: "Storlek",
          type: "select",
          allow_other: true,
          options: [%{label: "Small", label_sv: "Liten"}]
        },
        %{name: "Unanswered", name_sv: "Obesvarad", type: "text"}
      ])

    [diet, size, unanswered] = form.questions
    [small] = size.options

    {:ok, _} =
      Forms.save_response(
        ticket,
        response_params(%{diet.id => "Vegan", size.id => [small.id]}, %{
          "attendee_name" => "Ada Attendee",
          "attendee_email" => "ada@example.com"
        })
      )

    %{ticket: ticket, form: form, diet: diet, size: size, unanswered: unanswered}
  end

  test "has name, email and one column per question with display values", ctx do
    [header, row] =
      ctx |> Map.fetch!(:form) |> Map.fetch!(:event_id) |> export() |> responses_csv(ctx.form)

    assert ["Attendee name", "Attendee email", "Diet", "Size", "Unanswered"] =
             Enum.take(header, -5)

    assert ["Ada Attendee", "ada@example.com", "Vegan", "Small", ""] = Enum.take(row, -5)
  end

  test "archived questions are exported, labelled, only if they were answered", ctx do
    archive_question!(ctx.diet)
    archive_question!(ctx.unanswered)

    [header, row] = export(ctx.form.event_id) |> responses_csv(ctx.form)

    assert ["Attendee email", "Diet (archived)", "Size"] = Enum.take(header, -3)
    assert ["ada@example.com", "Vegan", "Small"] = Enum.take(row, -3)
  end

  test "lists tickets of the event without details in non-answered.csv", ctx do
    other =
      Tiki.OrdersFixtures.ticket_fixture(%{
        ticket_type_id: ctx.ticket.ticket_type_id,
        order_id: Tiki.OrdersFixtures.order_fixture(%{event_id: ctx.form.event_id}).id
      })

    [_header | rows] = export(ctx.form.event_id) |> Map.fetch!("non-answered.csv")

    assert Enum.map(rows, &Enum.at(&1, 1)) == [other.id]
  end

  test "two forms with the same name get separate files", ctx do
    {:ok, twin} =
      Forms.create_form(
        manager_scope(ctx.form.event_id),
        Tiki.Events.get_event!(ctx.form.event_id),
        %{
          name: ctx.form.name,
          description: "d",
          description_sv: "d"
        }
      )

    files = export(ctx.form.event_id)

    assert responses_csv(files, ctx.form)
    assert responses_csv(files, twin)
  end
end
