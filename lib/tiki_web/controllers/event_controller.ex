defmodule TikiWeb.EventController do
  use TikiWeb, :controller

  require Logger

  alias TikiWeb.AdminLive.Attendees.Columns

  def spec_schema(conn, _params) do
    json(conn, Tiki.EventSpecs.JsonSchema.schema())
  end

  # The event is put in the scope by UserAuth.assign_event_to_scope.
  def export_spec(%{assigns: %{current_scope: %{event: event} = scope}} = conn, _params) do
    case Tiki.EventSpecs.export(scope, event) do
      {:ok, spec} ->
        conn
        |> put_resp_content_type("application/json")
        |> put_resp_header(
          "content-disposition",
          ~s(attachment; filename="#{Tiki.EventSpecs.filename(event)}")
        )
        |> send_resp(200, Tiki.EventSpecs.to_json(spec))

      {:error, :unauthorized} ->
        conn |> put_status(403) |> text("Unauthorized")
    end
  end

  # The attendee table as CSV: the rows of every page, with the columns shown,
  # for the same params as the attendee page.
  def export_attendees(conn, %{"event_id" => event_id} = params) do
    scope = conn.assigns.current_scope
    event = Tiki.Events.get_event!(event_id) |> Tiki.Localizer.localize()

    with :ok <- Tiki.Policy.authorize(:event_view, scope.user, event) do
      columns = Columns.questions(scope, event) |> Columns.all() |> Columns.visible(params)
      # as the attendee page reads them; anonymised answers aren't linked to tickets
      drop = if Tiki.Forms.anonymized?(event), do: ["answer"], else: []
      params = params |> Map.drop(["event_id" | drop]) |> TikiWeb.LiveHelpers.list_url_params()
      tickets = Tiki.Orders.list_all_attendees(scope, event, params)
      filename = "#{Tiki.EventSpecs.slugify(event.name, "event")}-attendees.csv"

      conn
      |> put_resp_content_type("text/csv")
      |> put_resp_header("content-disposition", ~s(attachment; filename="#{filename}"))
      |> send_resp(200, columns |> Columns.rows(tickets) |> Columns.to_csv())
    else
      {:error, :unauthorized} -> conn |> put_status(403) |> text("Unauthorized")
    end
  end

  def export_form_answers(conn, %{"event_id" => event_id}) do
    event = Tiki.Events.get_event!(event_id)

    with {:ok, {name, binary}} <-
           Tiki.Forms.export_event_forms(conn.assigns.current_scope, event) do
      conn
      |> put_resp_content_type("application/zip")
      |> put_resp_header("content-disposition", ~s(attachment; filename="#{name}"))
      |> send_resp(200, binary)
    else
      {:error, :unauthorized} ->
        conn |> put_status(403) |> text("Unauthorized")

      {:error, reason} ->
        Logger.error("Form answers export failed for event #{event_id}: #{inspect(reason)}")
        conn |> put_status(500) |> text("Export failed")
    end
  end
end
