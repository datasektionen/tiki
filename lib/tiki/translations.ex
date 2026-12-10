defmodule Tiki.Translations do
  use Gettext, backend: TikiWeb.Gettext

  @behaviour Tiki.Translations

  # Translations are switched on and off at runtime with the `:llm_translations`
  # feature flag (/admin/feature-flags). They are off until the flag is enabled.
  #
  # The model is configured with `config :tiki, Tiki.Translations, model: ...`
  # (the TRANSLATIONS_MODEL env var in prod, see runtime.exs): a "provider:model"
  # string, or an inline model spec map (e.g. %{provider: :lmstudio, id: "qwen3.5-2b"}).
  # The provider's API key must be set in the environment (e.g. OPENAI_API_KEY).
  @default_model "openai:gpt-5.6-luna"
  @flag :llm_translations

  @system_prompt ~s"You are a professional translation assistant for an event hosting platform.
  Your task is to translate event-related content (titles, descriptions, form questions.) between English and Swedish.

  Guidelines:
  - Provide only the translated text, without explanations or commentary.
  - Maintain the original meaning and tone: concise, clear, and suitable for an event listing.
  - Do not add, omit, or infer information. Translate what is given, nothing more.
  - Keep formatting, capitalization, emojis, punctuation, and special characters intact.
  - For short phrases like event titles, keep the style natural in the target language.
  - If the text is already in the target language, return it unchanged.
  - Do not use em dashes or other -isms that are common for LLMs."

  @language %{"sv" => "Swedish", "en" => "English"}

  @callback enabled?() :: boolean()

  @callback generate_translation(text :: String.t(), lang :: String.t(), context :: String.t()) ::
              {:ok, String.t()} | {:error, String.t()}

  def enabled?, do: FunWithFlags.enabled?(@flag)

  def generate_translation("", _, _) do
    {:error, gettext("Please provide an input text to translate first.")}
  end

  def generate_translation(nil, _, _) do
    {:error, gettext("Please provide an input text to translate first.")}
  end

  # needs
  def generate_translation(text, language, type_context) do
    with {:ok, response} <-
           ReqLLM.generate_text(
             model(),
             ~s"Translate the following #{type_context} into #{@language[language]}:

#{text}",
             system_prompt: @system_prompt,
             reasoning_effort: :low
           ) do
      {:ok, ReqLLM.Response.text(response)}
    end
  end

  defp model do
    case Application.get_env(:tiki, __MODULE__, [])[:model] || @default_model do
      %{} = spec -> ReqLLM.model!(spec)
      spec -> spec
    end
  end
end
