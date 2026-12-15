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
end
