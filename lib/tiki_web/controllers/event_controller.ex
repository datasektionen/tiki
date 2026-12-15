defmodule TikiWeb.EventController do
  use TikiWeb, :controller

  require Logger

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
