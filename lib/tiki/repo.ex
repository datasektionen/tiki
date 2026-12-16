defmodule Tiki.Repo do
  use Ecto.Repo,
    otp_app: :tiki,
    adapter: Ecto.Adapters.Postgres

  import Ecto.Query

  alias __MODULE__.Page

  @doc """
  Runs `query` for one page, as a `Tiki.Repo.Page`. Two queries: the count, then the rows.

  Options:
    * `:page` - the page number, an integer or a string from the URL. A missing or
      invalid page shows the first page, a page past the end the last one.
    * `:page_size` - defaults to the `Tiki.Repo.Page` default.
  """
  @spec paginate(Ecto.Queryable.t(), keyword) :: Page.t()
  def paginate(query, opts \\ []) do
    size = opts[:page_size] || %Page{}.page_size
    total_count = count(query)
    total_pages = max(ceil(total_count / size), 1)

    page =
      case Integer.parse(to_string(opts[:page] || 1)) do
        {n, ""} -> n |> max(1) |> min(total_pages)
        _ -> 1
      end

    entries = query |> limit(^size) |> offset(^((page - 1) * size)) |> all()

    %Page{
      entries: entries,
      page: page,
      page_size: size,
      total_count: total_count,
      total_pages: total_pages
    }
  end

  @doc "Counts the rows of a list query, ignoring its preloads, select and order."
  def count(query) do
    query
    |> exclude(:preload)
    |> exclude(:select)
    |> exclude(:order_by)
    |> aggregate(:count)
  end

  @doc "Escapes `%`, `_` and `\\` for a LIKE pattern."
  def like_escape(term), do: String.replace(term, ~w(\\ % _), &("\\" <> &1))
end
