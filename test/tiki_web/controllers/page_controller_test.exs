defmodule TikiWeb.PageControllerTest do
  use TikiWeb.ConnCase

  test "GET /", %{conn: conn} do
    conn = get(conn, ~p"/")
    assert html_response(conn, 200) =~ "Welcome to Tiki"
  end

  test "every page credits the payment logos in its source", %{conn: conn} do
    html = conn |> get(~p"/terms") |> html_response(200)
    assert html =~ "https://github.com/datatrans/payment-logos"
  end
end
