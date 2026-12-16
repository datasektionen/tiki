defmodule TikiWeb.Component.PaginationTest do
  use ExUnit.Case, async: true

  import Phoenix.LiveViewTest
  import TikiWeb.Component.Pagination

  alias Tiki.Repo.Page

  defp render(page, total_count, params \\ %{}) do
    page_size = 10
    total_pages = max(ceil(total_count / page_size), 1)
    entries_count = max(min(page_size, total_count - (page - 1) * page_size), 0)

    page = %Page{
      entries: List.duplicate(:entry, entries_count),
      page: page,
      page_size: page_size,
      total_count: total_count,
      total_pages: total_pages
    }

    render_component(&pagination/1, page: page, path: "/list", params: params)
    |> LazyHTML.from_fragment()
  end

  defp pages(html), do: html |> LazyHTML.query("a[data-page]") |> LazyHTML.attribute("data-page")
  defp hrefs(html), do: html |> LazyHTML.query("a[data-page]") |> LazyHTML.attribute("href")

  test "pages shown: all when few, else first, last and around the current one" do
    # prev, pages, next
    assert pages(render(2, 70)) == ~w(1 1 2 3 4 5 6 7 3)
    assert pages(render(1, 120)) == ~w(1 2 3 4 5 12 2)
    assert pages(render(5, 120)) == ~w(4 1 4 5 6 12 6)
    assert pages(render(9, 120)) == ~w(8 1 8 9 10 11 12 10)

    assert render(5, 120)
           |> LazyHTML.query("[aria-current=page]")
           |> LazyHTML.attribute("data-page") == ["5"]
  end

  test "every page of a list has the same number of items, so the buttons don't move" do
    for total_pages <- 2..12 do
      counts =
        for page <- 1..total_pages do
          render(page, total_pages * 10) |> LazyHTML.query("nav > *") |> Enum.count()
        end

      # prev + next + one slot per page, at most 7 slots
      assert Enum.uniq(counts) == [min(total_pages, 7) + 2],
             "#{total_pages} pages: #{inspect(counts)}"
    end
  end

  test "prev is disabled on the first page, next on the last" do
    assert pages(render(1, 30)) == ~w(1 2 3 2)
    assert pages(render(3, 30)) == ~w(2 1 2 3)
  end

  test "links keep the params and leave page 1 out of the URL" do
    html = render(2, 30, %{"q" => "anna", "page" => "2"})

    assert hrefs(html) == [
             "/list?q=anna",
             "/list?q=anna",
             "/list?page=2&q=anna",
             "/list?page=3&q=anna",
             "/list?page=3&q=anna"
           ]

    assert render(2, 30) |> hrefs() |> hd() == "/list"
  end

  test "a single page or an empty list renders nothing" do
    assert render(1, 5) |> LazyHTML.query("nav") |> Enum.count() == 0
    assert render(1, 0) |> LazyHTML.query("nav") |> Enum.count() == 0
  end
end
