defmodule TikiWeb.Component.Pagination do
  @moduledoc false
  use TikiWeb.Component
  import TikiWeb.Component.Icon

  alias Tiki.Repo.Page

  @doc ~S"""
  Centered page buttons for a `Tiki.Repo.Page`: ‹ 1 … 4 5 6 … 12 ›. Pages are
  `patch` links to `path` with `params` and the page number, so the page is in
  the URL; page 1 leaves `page` out. Renders nothing for a single page; show the
  total count above the list instead.

  ## Examples

      <.pagination page={@page} path={~p"/admin/users"} params={@params} />
  """
  attr :page, Page, required: true
  attr :path, :string, required: true
  attr :params, :map, default: %{}, doc: "the list's URL params (filters, sort)"
  attr :class, :string, default: nil
  attr :rest, :global

  def pagination(%{page: %Page{total_pages: total}} = assigns) when total <= 1, do: ~H""

  def pagination(assigns) do
    %Page{page: current, total_pages: total} = assigns.page
    url = fn page -> page_url(assigns.path, assigns.params, page) end

    assigns =
      assign(assigns,
        current: current,
        total: total,
        pages: pages(current, total),
        url: url
      )

    ~H"""
    <nav
      aria-label={gettext("Pages")}
      class={classes(["flex flex-wrap items-center justify-center gap-0.5 text-sm sm:gap-1", @class])}
      {@rest}
    >
      <.page_link
        url={@url}
        page={@current - 1}
        disabled={@current == 1}
        aria-label={gettext("Previous page")}
      >
        <.icon name="hero-chevron-left-mini" class="size-4" />
      </.page_link>
      <%= for p <- @pages do %>
        <span
          :if={p == :gap}
          class="text-muted-foreground inline-flex h-8 w-8 items-center justify-center sm:w-10"
        >
          …
        </span>
        <.page_link :if={p != :gap} url={@url} page={p} current={p == @current}>
          {p}
        </.page_link>
      <% end %>
      <.page_link
        url={@url}
        page={@current + 1}
        disabled={@current == @total}
        aria-label={gettext("Next page")}
      >
        <.icon name="hero-chevron-right-mini" class="size-4" />
      </.page_link>
    </nav>
    """
  end

  attr :url, :any, required: true
  attr :page, :integer, required: true
  attr :current, :boolean, default: false
  attr :disabled, :boolean, default: false
  attr :rest, :global
  slot :inner_block, required: true

  defp page_link(%{disabled: true} = assigns) do
    ~H"""
    <span
      aria-disabled="true"
      class="border-input inline-flex h-8 w-8 items-center justify-center rounded-md border opacity-50 sm:w-10"
      {@rest}
    >
      {render_slot(@inner_block)}
    </span>
    """
  end

  defp page_link(assigns) do
    ~H"""
    <.link
      patch={@url.(@page)}
      aria-current={@current && "page"}
      data-page={@page}
      class={[
        "inline-flex h-8 w-8 items-center justify-center rounded-md border transition-colors sm:w-10",
        if(@current,
          do: "bg-primary text-primary-foreground border-primary",
          else: "border-input bg-background hover:bg-accent hover:text-accent-foreground"
        )
      ]}
      {@rest}
    >
      {render_slot(@inner_block)}
    </.link>
    """
  end

  defp page_url(path, params, page) do
    params = if page == 1, do: Map.delete(params, "page"), else: Map.put(params, "page", page)

    if params == %{}, do: path, else: path <> "?" <> Plug.Conn.Query.encode(params)
  end

  # Always 7 slots once there are more than 7 pages, so the buttons don't move
  # between pages: 1 2 3 4 5 … 12, 1 … 5 6 7 … 12, 1 … 8 9 10 11 12.
  defp pages(_current, total) when total <= 7, do: Enum.to_list(1..total)
  defp pages(current, total) when current <= 4, do: Enum.to_list(1..5) ++ [:gap, total]

  defp pages(current, total) when current >= total - 3,
    do: [1, :gap | Enum.to_list((total - 4)..total)]

  defp pages(current, total), do: [1, :gap, current - 1, current, current + 1, :gap, total]
end
