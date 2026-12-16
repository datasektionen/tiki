defmodule Tiki.Repo.Page do
  @moduledoc """
  One page of a list, from `Tiki.Repo.paginate/2`.

  List functions follow one convention: `list_things(scope, params, opts)` takes
  the flat URL params (`q`, filters, `sort`, `page`) and returns a `Tiki.Repo.Page`.
  Each context filters and sorts with plain private functions
  (`filter_things/2`, `order_things/2`).
  """
  defstruct entries: [], page: 1, page_size: 50, total_count: 0, total_pages: 1

  @type t(entry) :: %__MODULE__{
          entries: [entry],
          page: pos_integer,
          page_size: pos_integer,
          total_count: non_neg_integer,
          total_pages: pos_integer
        }

  @type t :: t(term)

  @doc "The 1-based index of the first and last entry on the page, for \"51–100 of 140\"."
  def range(%__MODULE__{entries: []}), do: {0, 0}

  def range(%__MODULE__{} = page) do
    first = (page.page - 1) * page.page_size + 1
    {first, first + length(page.entries) - 1}
  end
end
