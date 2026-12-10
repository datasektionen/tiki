defmodule Tiki.Support.TranslationsMock do
  @moduledoc """
  Test double for `Tiki.Translations`.

  By default it answers right away with `"<lang>: <text>"`. A test that wants to
  control when (and with what) a translation finishes calls `manual/0`. The mock
  then sends `{:translation_requested, task_pid, text}` to the test process and
  waits for `{:translation_reply, result}`.
  """
  @behaviour Tiki.Translations

  def manual, do: Process.put(__MODULE__, :manual)

  def reply(task_pid, result), do: send(task_pid, {:translation_reply, result})

  def generate_translation(text, _lang, _type_context) when text in [nil, ""],
    do: {:error, "Please provide an input text to translate first."}

  def generate_translation(text, lang, _type_context) do
    case manual_caller(Process.get(:"$callers", [])) do
      nil ->
        {:ok, "#{lang}: #{text}"}

      pid ->
        send(pid, {:translation_requested, self(), text})

        receive do
          {:translation_reply, result} -> result
        after
          5_000 -> {:error, "translation mock timed out"}
        end
    end
  end

  # Walk the $callers chain (async task -> LiveView -> test) to find the test
  # process that switched the mock to manual mode.
  defp manual_caller(pids) do
    Enum.find_value(pids, fn pid ->
      case Process.info(pid, :dictionary) do
        {:dictionary, dict} ->
          if dict[__MODULE__] == :manual,
            do: pid,
            else: manual_caller(Keyword.get(dict, :"$callers", []))

        nil ->
          nil
      end
    end)
  end
end
