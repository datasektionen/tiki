defmodule Tiki.EventSpecs.Times do
  @moduledoc """
  Passes over the time fields of raw spec data (fields of type
  `Tiki.Types.DatetimeStockholm`), before it is decoded.

  `shift/2` moves every time by whole calendar days in Stockholm wall-clock
  time, so 18:00 stays 18:00 across a DST switch (a fixed number of seconds
  would not). It returns plain spec data, so a previewed spec imports as it is.
  """

  # Messages are returned untranslated; dgettext_noop marks them for extraction.
  use Gettext, backend: TikiWeb.Gettext

  alias Tiki.EventSpecs.Root
  alias Tiki.Types.DatetimeStockholm

  @zone "Europe/Stockholm"

  @doc """
  Shifts every time so the event starts on `date`. Shifted times are written
  as RFC 3339 with the Stockholm offset. Does nothing for a nil date or a
  spec without a valid event start time (decode reports the latter).

  Errors when a shifted time falls in a DST gap. A time in the hour that
  repeats when DST ends gets the first (summer time) of the two.
  """
  def shift(data, nil), do: {:ok, data}

  def shift(data, %Date{} = date) do
    with %{"event" => %{"start_time" => start}} <- data,
         {:ok, %DateTime{} = start} <- DatetimeStockholm.cast(start),
         days when days != 0 <- Date.diff(date, start |> local() |> DateTime.to_date()) do
      case Root.map_reduce_entries(data, [], &shift_entry(&1, &2, days)) do
        {data, []} -> {:ok, data}
        {_data, errors} -> {:error, Enum.sort(errors)}
      end
    else
      _ -> {:ok, data}
    end
  end

  defp shift_entry(entry, errors, days) do
    Enum.reduce(times(entry), {entry.data, errors}, fn {field, dt}, {data, errors} ->
      naive = dt |> local() |> DateTime.to_naive() |> NaiveDateTime.add(days, :day)

      case DateTime.from_naive(naive, @zone) do
        {:ok, shifted} ->
          {Map.put(data, field, DateTime.to_iso8601(shifted)), errors}

        # The repeated hour when DST ends: take the first (summer time) one.
        {:ambiguous, shifted, _} ->
          {Map.put(data, field, DateTime.to_iso8601(shifted)), errors}

        _gap ->
          {data,
           [
             {"#{entry.path}.#{field}",
              {dgettext_noop("errors", "does not exist in Stockholm time"), []}}
             | errors
           ]}
      end
    end)
  end

  @doc """
  Warns about every time whose offset differs from Stockholm's at that
  instant, usually a date changed without its offset across a DST switch.
  Naive times are Stockholm time already, so they never warn.

      iex> warnings(%{"event" => %{"start_time" => "2026-11-20T18:00:00+02:00"}})
      [{"event.start_time", {"%{written} on %{date} is %{local} Stockholm time. Did you mean %{expected}?",
         written: "18:00+02:00", date: "2026-11-20", local: "17:00", expected: "+01:00"}}]
  """
  def warnings(data) do
    for entry <- Root.entries(data),
        {field, _dt} <- times(entry),
        warning <- offset_warning(entry.data[field]),
        do: {"#{entry.path}.#{field}", warning}
  end

  # The time fields of an entry that hold a valid time: [{field, datetime}].
  defp times(entry) do
    for field <- Tiki.EventSpec.options(struct(entry.schema)).fields,
        entry.schema.__schema__(:type, field) == DatetimeStockholm,
        key <- [to_string(field)],
        {:ok, %DateTime{} = dt} <- [DatetimeStockholm.cast(entry.data[key])],
        do: {key, dt}
  end

  defp offset_warning(string) do
    with {:ok, dt, offset} <- DateTime.from_iso8601(string),
         local = local(dt),
         stockholm_offset = local.utc_offset + local.std_offset,
         true <- offset != stockholm_offset do
      written = NaiveDateTime.add(DateTime.to_naive(dt), offset, :second)

      [
        {dgettext_noop(
           "errors",
           "%{written} on %{date} is %{local} Stockholm time. Did you mean %{expected}?"
         ),
         written: hh_mm(written) <> format_offset(offset),
         date: Date.to_iso8601(NaiveDateTime.to_date(written)),
         local: hh_mm(local),
         expected: format_offset(stockholm_offset)}
      ]
    else
      _ -> []
    end
  end

  defp local(dt), do: DateTime.shift_zone!(dt, @zone)

  defp hh_mm(time), do: Calendar.strftime(time, "%H:%M")

  defp format_offset(seconds) do
    sign = if seconds < 0, do: "-", else: "+"
    minutes = div(abs(seconds), 60)
    pad = &String.pad_leading(Integer.to_string(&1), 2, "0")
    "#{sign}#{pad.(div(minutes, 60))}:#{pad.(rem(minutes, 60))}"
  end
end
