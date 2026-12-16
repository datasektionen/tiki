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
end
