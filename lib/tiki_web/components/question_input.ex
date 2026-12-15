defmodule TikiWeb.Component.QuestionInput do
  @moduledoc """
  Renders the input for one question of a form, for every question type: the
  label, the description, the column width in the attendee grid and the errors.
  """
  use TikiWeb.Component

  import TikiWeb.Component.Input, only: [input: 1]
  import TikiWeb.CoreComponents, only: [error: 1, icon: 1, translate_error: 1]

  alias Tiki.Forms.Question

  @radio_class "aspect-square border-primary text-foreground size-4 rounded-full border shadow-sm focus:ring-0 focus:ring-offset-0 dark:bg-background dark:checked:bg-dark-radio"
  @checkbox_class "border-primary text-primary bg-background size-4 rounded-sm shadow-sm checked:bg-primary focus:ring-0 dark:checked:bg-dark-checkmark dark:checked:text-primary"

  @doc """
  Renders the input for one answer of a response form.

  `field` is the `:values` field of an answer (`<.inputs_for field={@form[:answers]}>`).
  Every answer is a list of strings, so every input posts to `...[values][]`.
  `question` should be localized: select options are `%Tiki.Forms.Option{}` with
  `id` as the submitted value and `label` as the shown text.

  Place it in a `grid-cols-1 sm:grid-cols-6` grid: it sets its own column span.
  """
  attr :question, Question, required: true
  attr :field, Phoenix.HTML.FormField, required: true
  attr :class, :string, default: nil

  def question_input(assigns) do
    ~H"""
    <div id={"question-#{@question.id}"} class={classes([column_width(@question), @class])}>
      <.answer_input question={@question} field={@field} />
      <p
        :if={@question.description not in [nil, ""]}
        class="text-muted-foreground mt-2 text-sm"
      >
        {@question.description}
      </p>
      <p
        :if={@question.sensitive}
        id={"question-#{@question.id}-purpose"}
        class="text-muted-foreground mt-2 flex items-start gap-1.5 text-sm"
      >
        <.icon name="hero-shield-check" class="size-4 mt-0.5 shrink-0" />
        <span>
          {gettext("Sensitive information. Why we ask: %{purpose}",
            purpose: @question.purpose
          )}
        </span>
      </p>
    </div>
    """
  end

  defp column_width(%{type: :multi_select}), do: "sm:col-span-4"
  defp column_width(%{type: :select, allow_other: true}), do: "sm:col-span-4"
  defp column_width(%{type: type}) when type in [:text_area, :checkbox], do: "sm:col-span-6"
  defp column_width(_question), do: "sm:col-span-3"

  attr :question, Question, required: true
  attr :field, Phoenix.HTML.FormField, required: true

  # With "Other", a select is a list of radio buttons (like Google Forms'
  # multiple choice), so "Other" can sit next to the options.
  defp answer_input(%{question: %{type: :select, allow_other: true}} = assigns) do
    assigns =
      assigns
      |> assign(:selected, values(assigns.field))
      |> assign(:errors, errors(assigns.field))
      |> assign_other()

    ~H"""
    <fieldset id={@field.id <> "_choices"}>
      <legend class="text-foreground text-sm font-medium leading-6">{@question.name}</legend>
      <div class="mt-2 flex flex-col gap-2">
        <%!-- Keeps the key in the params when nothing is chosen --%>
        <input type="hidden" name={@field.name <> "[]"} value="" />
        <label
          :for={option <- Question.active_options(@question)}
          class="flex items-center gap-3 text-sm"
        >
          <input
            type="radio"
            id={"#{@field.id}_#{option.id}"}
            name={@field.name <> "[]"}
            value={option.id}
            checked={option.id in @selected}
            class={radio_class()}
          />
          {option.label}
        </label>
        <.other_option field={@field} value={@other} type="radio" />
        <.error :for={msg <- @errors}>{msg}</.error>
      </div>
    </fieldset>
    """
  end

  defp answer_input(%{question: %{type: :select}} = assigns) do
    assigns =
      assigns
      |> assign(:single, single_field(assigns.field))
      |> assign(:options, Enum.map(Question.active_options(assigns.question), &{&1.label, &1.id}))

    ~H"""
    <.input
      field={@single}
      type="select"
      options={@options}
      prompt={gettext("Choose an option")}
      label={@question.name}
    />
    """
  end

  defp answer_input(%{question: %{type: :multi_select}} = assigns) do
    assigns =
      assigns
      |> assign(:selected, values(assigns.field))
      |> assign(:errors, errors(assigns.field))
      |> assign_other()

    ~H"""
    <fieldset id={@field.id <> "_choices"}>
      <legend class="text-foreground text-sm font-medium leading-6">{@question.name}</legend>
      <div class="mt-2 flex flex-col gap-2">
        <%!-- Keeps the key in the params when nothing is ticked --%>
        <input type="hidden" name={@field.name <> "[]"} value="" />
        <label
          :for={option <- Question.active_options(@question)}
          class="flex items-center gap-3 text-sm"
        >
          <input
            type="checkbox"
            id={"#{@field.id}_#{option.id}"}
            name={@field.name <> "[]"}
            value={option.id}
            checked={option.id in @selected}
            class={checkbox_class()}
          />
          {option.label}
        </label>
        <.other_option :if={@question.allow_other} field={@field} value={@other} type="checkbox" />
        <.error :for={msg <- @errors}>{msg}</.error>
      </div>
    </fieldset>
    """
  end

  defp answer_input(%{question: %{type: :checkbox}} = assigns) do
    assigns =
      assigns
      |> assign(:checked, "true" in values(assigns.field))
      |> assign(:errors, errors(assigns.field))

    ~H"""
    <div>
      <%!-- Posts [] when unticked --%>
      <input type="hidden" name={@field.name <> "[]"} value="" />
      <label class="flex items-start gap-3 text-sm">
        <input
          type="checkbox"
          id={@field.id}
          name={@field.name <> "[]"}
          value="true"
          checked={@checked}
          class={["mt-0.5 shrink-0", checkbox_class()]}
        />
        <span>
          {@question.name}<span :if={@question.required} class="text-muted-foreground"> *</span>
        </span>
      </label>
      <.error :for={msg <- @errors}>{msg}</.error>
    </div>
    """
  end

  defp answer_input(%{question: %{type: :text_area}} = assigns) do
    assigns = assign(assigns, :single, single_field(assigns.field))

    ~H"""
    <.input field={@single} type="textarea" label={@question.name} />
    """
  end

  defp answer_input(%{question: %{type: :email}} = assigns) do
    assigns = assign(assigns, :single, single_field(assigns.field))

    ~H"""
    <.input field={@single} type="email" label={@question.name} />
    """
  end

  defp answer_input(assigns) do
    assigns = assign(assigns, :single, single_field(assigns.field))

    ~H"""
    <.input field={@single} type="text" label={@question.name} />
    """
  end

  # The "Other" row: a checkbox or radio followed by an underlined text input on
  # the same line. Only the text is posted (into the same values list as the
  # options): any value that isn't an option id is the other answer. The toggle
  # posts nothing (a radio toggle posts "", which is dropped); the .OtherOption
  # hook keeps toggle and text in step across the whole fieldset, and
  # phx-update="ignore" stops the server from unticking it while the text is
  # still empty.
  attr :field, Phoenix.HTML.FormField, required: true
  attr :value, :string, default: nil
  attr :type, :string, values: ~w(checkbox radio), required: true

  defp other_option(assigns) do
    ~H"""
    <div
      id={@field.id <> "_other_row"}
      phx-hook=".OtherOption"
      class="flex items-center gap-3 text-sm"
    >
      <input
        type={@type}
        id={@field.id <> "_other_toggle"}
        name={@type == "radio" && @field.name <> "[]"}
        value=""
        checked={@value not in [nil, ""]}
        phx-update="ignore"
        autocomplete="off"
        data-other-toggle
        class={if @type == "radio", do: radio_class(), else: checkbox_class()}
      />
      <label for={@field.id <> "_other_toggle"} class="shrink-0">{gettext("Other:")}</label>
      <input
        type="text"
        id={@field.id <> "_other"}
        name={@field.name <> "[]"}
        value={@value}
        aria-label={gettext("Other")}
        data-other-text
        class="border-input min-w-0 flex-1 border-0 border-b bg-transparent px-0 py-0.5 text-sm focus:border-primary focus:outline-hidden focus:ring-0"
      />
    </div>
    <script :type={Phoenix.LiveView.ColocatedHook} name=".OtherOption">
      export default {
        mounted() {
          const group = this.el.closest("fieldset");
          const text = () => this.el.querySelector("[data-other-text]");
          const toggle = () => this.el.querySelector("[data-other-toggle]");

          this.onChange = (e) => {
            if (e.target === toggle() && toggle().checked) {
              text().focus();
            } else if (e.target !== text() && !toggle().checked && text().value !== "") {
              text().value = "";
              text().dispatchEvent(new Event("input", { bubbles: true }));
            }
          };
          this.onInput = (e) => {
            if (e.target === text() && text().value.trim() !== "") toggle().checked = true;
          };

          // The browser may restore a stale toggle on reload; trust the text.
          toggle().checked = text().value.trim() !== "";

          group.addEventListener("change", this.onChange);
          group.addEventListener("input", this.onInput);
          this.group = group;
        },
        destroyed() {
          this.group.removeEventListener("change", this.onChange);
          this.group.removeEventListener("input", this.onInput);
        }
      }
    </script>
    """
  end

  # Every option id, archived ones too: an answer that chose an option archived
  # since is not "Other" text. It is just no longer shown or posted.
  defp assign_other(assigns) do
    option_ids = Enum.map(assigns.question.options, & &1.id)
    other = assigns.field |> values() |> Enum.reject(&(&1 in option_ids)) |> List.first()
    assign(assigns, :other, other)
  end

  # The field's values without blanks. When a submitted answer equals the saved
  # one, the changeset has no change and the field shows the raw params, which
  # still include the "" posted by the hidden inputs and empty text boxes.
  defp values(%Phoenix.HTML.FormField{value: value}) do
    value |> List.wrap() |> Enum.reject(&(&1 in [nil, ""]))
  end

  # A `values` field as a field holding one option id or string, still posting a
  # list. For a select with "Other", the other text is shown in its own input.
  defp single_field(%Phoenix.HTML.FormField{} = field) do
    %{field | name: field.name <> "[]", value: List.first(values(field))}
  end

  defp errors(field) do
    if Phoenix.Component.used_input?(field),
      do: Enum.map(field.errors, &translate_error/1),
      else: []
  end

  defp checkbox_class, do: @checkbox_class
  defp radio_class, do: @radio_class
end
