defmodule TikiWeb.LiveHelpers do
  use Phoenix.LiveView

  def assign_breadcrumbs(socket, crumbs) do
    # Translate the crumbs
    crumbs =
      Enum.map(crumbs, fn {label, url} -> {Gettext.gettext(TikiWeb.Gettext, label || ""), url} end)

    assign(socket, breadcrumbs: crumbs)
  end

  def time_to_string(time, opts \\ [])
  def time_to_string(nil, _opts), do: ""

  # A date has no time zone: format it as is, with the same options.
  def time_to_string(%Date{} = date, opts) do
    date
    |> Tiki.Cldr.Date.to_string!(cldr_opts(opts))
    |> String.capitalize()
  end

  def time_to_string(%NaiveDateTime{} = time, opts) do
    DateTime.from_naive!(time, "Etc/UTC")
    |> time_to_string(opts)
  end

  def time_to_string(time, opts) do
    timezone = Keyword.get(opts, :timezone, "Europe/Stockholm")
    {:ok, time} = DateTime.shift_zone(time, timezone)

    Tiki.Cldr.DateTime.to_string!(time, cldr_opts(opts))
    |> String.capitalize()
  end

  @doc """
  Formats the date of a `Date` or `DateTime`, for use inside a sentence: "13 January
  2023", "13 januari 2023". A `DateTime` is first shifted to `:timezone` (default
  Europe/Stockholm). `:format` defaults to `:long`.
  """
  def date_to_string(date, opts \\ [])

  def date_to_string(%DateTime{} = time, opts) do
    time
    |> DateTime.shift_zone!(Keyword.get(opts, :timezone, "Europe/Stockholm"))
    |> DateTime.to_date()
    |> date_to_string(opts)
  end

  def date_to_string(%Date{} = date, opts) do
    Tiki.Cldr.Date.to_string!(
      date,
      [format: Keyword.get(opts, :format, :long)] ++ Keyword.take(opts, [:locale])
    )
  end

  def image_url(path, opts \\ [])
  def image_url(nil, _opts), do: nil

  def image_url(path, opts) do
    path = if path |> String.starts_with?("/"), do: path, else: "/" <> path

    width = Keyword.get(opts, :width, nil)
    height = Keyword.get(opts, :height, nil)

    Imgproxy.new(path)
    |> Imgproxy.set_extension("webp")
    |> Imgproxy.resize(width, height)
    |> to_string()
  end

  @doc "A number with the locale's thousands separator: 2 704 (sv), 2,704 (en)."
  def format_number(number) do
    Tiki.Cldr.Number.to_string!(number, locale: Gettext.get_locale(TikiWeb.Gettext))
  end

  def format_sek(amount, opts \\ []) do
    locale = Keyword.get(opts, :locale, Gettext.get_locale(TikiWeb.Gettext))
    currency_digits = Keyword.get(opts, :currency_digits, :cash)

    Tiki.Cldr.Number.to_string!(amount,
      locale: locale,
      currency_digits: currency_digits,
      currency: "SEK"
    )
  end

  defp cldr_opts(opts),
    do: [format: Keyword.get(opts, :format, :yMMMEd)] ++ Keyword.take(opts, [:locale])

  @doc """
  Streams the rows of a `Tiki.Repo.Page` as `name`, replacing the ones shown, and
  assigns the page without them as `@page` for the count and `<.pagination>`. The
  rows live in the stream only, so the LiveView doesn't keep them in memory.

      socket |> stream_page(:users, Accounts.list_users(scope, params))
  """
  def stream_page(socket, name, %Tiki.Repo.Page{} = page) do
    socket
    |> assign(:page, %{page | entries: []})
    |> stream(name, page.entries, reset: true)
  end

  @doc """
  The URL params of a list, without Phoenix's `_target`/`_unused_*` form keys and
  empty values, ready for `push_patch` or a list function. A list (checkboxes,
  `ticket_type[]`) becomes `id1,id2`. A map of lists (`answer[96][]`) stays one,
  as its values can contain commas. Contexts ignore keys and values they don't
  know, so a broken URL still shows a list.
  """
  def list_url_params(params) do
    params
    |> Map.new(fn
      {key, values} when is_list(values) ->
        {key, values |> drop_empty() |> Enum.join(",")}

      {key, %{} = nested} ->
        {key, for({k, v} <- nested, v = drop_empty(v), v != [], into: %{}, do: {k, v})}

      pair ->
        pair
    end)
    |> Map.reject(fn {key, value} ->
      String.starts_with?(key, "_") or value in [nil, "", %{}]
    end)
  end

  # only text: a URL like `answer[1][x]=y` gives a map
  defp drop_empty(values), do: values |> List.wrap() |> Enum.filter(&(is_binary(&1) and &1 != ""))
end
