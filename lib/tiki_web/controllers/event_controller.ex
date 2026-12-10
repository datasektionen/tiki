defmodule TikiWeb.EventController do
  use TikiWeb, :controller

  def export_form_answers(conn, %{"event_id" => event_id}) do
    event = Tiki.Events.get_event!(event_id)

    with {:ok, {name, binary}} <-
           Tiki.Forms.export_event_forms(conn.assigns.current_scope, event) do
      conn
      |> put_resp_content_type("application/zip")
      |> put_resp_header("content-disposition", ~s(attachment; filename="#{name}"))
      |> send_resp(200, binary)
    else
      {:error, :unauthorized} -> conn |> put_status(403) |> text("Unauthorized")
      {:error, error} -> conn |> put_status(500) |> text(error)
    end
  end
end
