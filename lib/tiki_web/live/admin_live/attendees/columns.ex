defmodule TikiWeb.AdminLive.Attendees.Columns do
  @moduledoc """
  The columns of the attendee table, and their values as text, so the table and
  its exports (CSV and copied rows) show the same.
  """
  use Gettext, backend: TikiWeb.Gettext

  alias Tiki.Forms
  alias Tiki.Localizer
  alias Tiki.Orders
  alias TikiWeb.Component.DataTable

  # shown without a `cols` param; the name is always shown
  @default ~w(email ticket_type purchased checked_in)

  def default, do: @default

  @doc """
  The questions to show as columns: none once the answers are anonymised, as
  they aren't linked to tickets any more.
  """
  def questions(scope, event) do
    if Forms.anonymized?(event), do: [], else: Forms.list_event_questions(scope, event)
  end

  @doc "All the columns, the questions' after the fixed ones."
  def all(questions) do
    sortable = Orders.attendee_sorts()

    [
      {"name", gettext("Name"), "minmax(14rem, 1.5fr)"},
      {"email", gettext("Email"), "minmax(14rem, 1.5fr)"},
      {"ticket_type", gettext("Ticket type"), "minmax(9rem, 1fr)"},
      {"purchased", gettext("Purchased"), "8rem"},
      {"checked_in", gettext("Checked in"), "8rem"}
    ]
    |> Enum.map(fn {key, label, width} ->
      %{key: key, label: label, width: width, sortable: key in sortable}
    end)
    |> Enum.concat(
      Enum.map(questions, fn question ->
        %{
          key: "q#{question.id}",
          label: question.name,
          width: "minmax(10rem, 1fr)",
          sortable: true,
          question: question
        }
      end)
    )
  end

  @doc "The columns the `cols` param shows."
  def visible(columns, params), do: DataTable.visible_columns(columns, params["cols"], @default)

  @doc "A header of the labels, then a row of texts per ticket."
  def rows(columns, tickets) do
    [
      Enum.map(columns, & &1.label)
      | Enum.map(tickets, fn ticket -> Enum.map(columns, &text(&1, ticket)) end)
    ]
  end

  @doc "A cell as text, empty when there's no value."
  def text(%{key: "name"}, ticket), do: ticket.name || ""
  def text(%{key: "email"}, ticket), do: ticket.email || ""
  def text(%{key: "ticket_type"}, ticket), do: Localizer.localize(ticket.ticket_type).name
  def text(%{key: "purchased"}, ticket), do: format_time(ticket.order.inserted_at)
  def text(%{key: "checked_in"}, ticket), do: format_time(ticket.checked_in_at)

  def text(%{question: question}, ticket),
    do: Forms.answer_text(ticket.form_response, question) || ""

  # Swedish time, in a format spreadsheets read as a date
  defp format_time(nil), do: ""
  defp format_time(time), do: time |> local_time() |> Calendar.strftime("%Y-%m-%d %H:%M")

  @doc "A UTC naive datetime in Swedish time."
  def local_time(%NaiveDateTime{} = time),
    do: time |> DateTime.from_naive!("Etc/UTC") |> DateTime.shift_zone!("Europe/Stockholm")

  @doc "Rows as CSV."
  def to_csv(rows) do
    rows
    |> Enum.map(fn row -> Enum.map(row, &Forms.csv_cell/1) end)
    |> NimbleCSV.RFC4180.dump_to_iodata()
    |> IO.iodata_to_binary()
  end

  @doc """
  Rows as tab separated text, which spreadsheets split into cells when pasted.
  Tabs and line breaks in a cell become spaces.
  """
  def to_tsv(rows) do
    Enum.map_join(rows, "\n", fn row ->
      Enum.map_join(row, "\t", &(&1 |> Forms.csv_cell() |> String.replace(~r/[\t\r\n]+/, " ")))
    end)
  end
end
