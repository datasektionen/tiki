defmodule TikiWeb.BilingualTranslation do
  @moduledoc """
  The "Generate translation" flow behind `<.bilingual_input>`, shared by every
  LiveView and LiveComponent that uses it.

  The translation runs with `start_async/3`, keyed by the target input name.
  Its state lives in the `@translation` assign (pass `translation={@translation}`
  to `<.bilingual_input>`): `pending` target names show a spinner on their button,
  and `errors` are shown under the target field. Errors are kept next to the field
  rather than in the flash because a LiveComponent's flash is only shown when it
  redirects.

  Nothing is written into the form until the result arrives, and the result is
  only written if the source field still holds the text that was translated.

  ## Usage

      # mount/1, or update/2 in a LiveComponent
      socket = BilingualTranslation.init(socket)

      def handle_event("generate_translation", params, socket),
        do: {:noreply, BilingualTranslation.start(socket, params, socket.assigns.form)}

      def handle_async({:translation, _} = key, result, socket),
        do: {:noreply, BilingualTranslation.finish(socket, key, result, socket.assigns.form, &validate/2)}

  The third argument is the form state to read and write: a `Phoenix.HTML.Form`
  for flat forms, or a map of params for nested forms whose params must be
  rebuilt first (see the form builder). `validate/2` takes the socket and the new
  params and assigns the re-validated changeset, like the "validate" event does.
  """

  use Gettext, backend: TikiWeb.Gettext

  import Phoenix.Component, only: [assign: 3, update: 3]
  import Phoenix.LiveView, only: [start_async: 3]

  @translations Application.compile_env(:tiki, :translations_module, Tiki.Translations)

  @doc """
  Whether LLM translations are switched on (the `:llm_translations` feature flag).
  When off, `<.bilingual_input>` hides its "Generate translation" buttons.
  """
  def enabled?, do: @translations.enabled?()

  def init(socket) do
    if Map.has_key?(socket.assigns, :translation),
      do: socket,
      else: assign(socket, :translation, %{pending: MapSet.new(), errors: %{}})
  end

  def start(
        socket,
        %{
          "from_name" => from_name,
          "to_name" => to_name,
          "to_lang" => to_lang,
          "type_context" => type_context
        },
        form_or_params
      ) do
    source_text = get_param(params(form_or_params, [from_name]), path(from_name))

    cond do
      not enabled?() ->
        put_error(socket, to_name, gettext("Translations are currently disabled."))

      blank?(source_text) ->
        put_error(socket, to_name, gettext("Please provide an input text to translate first."))

      true ->
        socket
        |> update(:translation, fn t ->
          %{t | pending: MapSet.put(t.pending, to_name), errors: Map.delete(t.errors, to_name)}
        end)
        |> start_async({:translation, to_name}, fn ->
          {from_name, source_text,
           @translations.generate_translation(source_text, to_lang, type_context)}
        end)
    end
  end

  def finish(socket, {:translation, to_name}, result, form_or_params, validate) do
    socket = update(socket, :translation, &%{&1 | pending: MapSet.delete(&1.pending, to_name)})

    case result do
      {:ok, {from_name, source_text, {:ok, translation}}} ->
        params = params(form_or_params, [from_name, to_name])
        {parent, [field]} = Enum.split(path(to_name), -1)

        # Drop the result if the source was edited, or its question removed or
        # moved, while the translation was running.
        if get_param(params, path(from_name)) == source_text and
             is_map(get_param(params, parent)) do
          params =
            update_param(params, parent, fn p ->
              p |> Map.put(field, translation) |> Map.delete("_unused_" <> field)
            end)

          validate.(socket, params)
        else
          socket
        end

      {:ok, {_from_name, _source_text, {:error, reason}}} ->
        failed(socket, to_name, reason)

      {:exit, {%{__exception__: true} = exception, _stacktrace}} ->
        failed(socket, to_name, exception)

      {:exit, _reason} ->
        failed(socket, to_name, gettext("unknown error"))
    end
  end

  defp failed(socket, to_name, reason) do
    put_error(
      socket,
      to_name,
      gettext("Failed to generate translation: %{reason}", reason: format_reason(reason))
    )
  end

  defp put_error(socket, to_name, message),
    do: update(socket, :translation, &%{&1 | errors: Map.put(&1.errors, to_name, message)})

  # A flat form only has params for fields the user has touched (none right after
  # mount), so the fields involved are filled in from their current values.
  defp params(%Phoenix.HTML.Form{source: source} = form, names) do
    Enum.reduce(names, source.params || %{}, fn name, params ->
      case path(name) do
        [key] -> Map.put_new_lazy(params, key, fn -> field_value(form, key) end)
        _ -> params
      end
    end)
  end

  defp params(%{} = params, _names), do: params

  defp field_value(form, key) do
    Phoenix.HTML.Form.input_value(form, String.to_existing_atom(key))
  rescue
    ArgumentError -> nil
  end

  # "form[questions][2][name_sv]" -> ["questions", "2", "name_sv"]
  defp path(name) do
    ~r/\[([^\]]+)\]/ |> Regex.scan(name, capture: :all_but_first) |> List.flatten()
  end

  defp get_param(value, []), do: value
  defp get_param(%{} = params, [key | rest]), do: get_param(Map.get(params, key), rest)
  defp get_param(_, _), do: nil

  defp update_param(params, [], fun), do: fun.(params)

  defp update_param(params, [key | rest], fun),
    do: Map.update!(params, key, &update_param(&1, rest, fun))

  defp blank?(value), do: not is_binary(value) or String.trim(value) == ""

  defp format_reason(reason) when is_binary(reason), do: reason
  defp format_reason(%{__exception__: true} = e), do: Exception.message(e)
  defp format_reason(reason), do: inspect(reason)
end
