defmodule TikiWeb.Component.Input do
  @moduledoc false
  use TikiWeb.Component

  import TikiWeb.Component.Label
  import TikiWeb.CoreComponents, only: [error: 1, icon: 1]

  @doc """
  Renders an input with label and error messages.

  A `Phoenix.HTML.FormField` may be passed as argument,
  which is used to retrieve the input name, id, and values.
  Otherwise all attributes may be passed explicitly.

  ## Types

  This function accepts all HTML input types, considering that:

    * You may also set `type="select"` to render a `<select>` tag

    * `type="checkbox"` is used exclusively to render boolean values

    * For live file uploads, see `Phoenix.Component.live_file_input/1`

  See https://developer.mozilla.org/en-US/docs/Web/HTML/Element/input
  for more information. Unsupported types, such as hidden and radio,
  are best written directly in your templates.

  ## Examples

      <.input field={@form[:email]} type="email" />
      <.input name="my-input" errors={["oh no!"]} />
  """
  attr :id, :any, default: nil
  attr :name, :any
  attr :label, :string, default: nil
  attr :value, :any
  attr :default, :any

  attr :type, :string,
    default: "text",
    values:
      ~w(checkbox color date datetime-local naive-datetime-utc email file month number password
               range search select tel text textarea time url week hidden)

  attr :field, Phoenix.HTML.FormField,
    doc: "a form field struct retrieved from the form, for example: @form[:email]"

  attr :errors, :list, default: []
  attr :checked, :boolean, doc: "the checked flag for checkbox inputs"
  attr :prompt, :string, default: nil, doc: "the prompt for select inputs"
  attr :options, :list, doc: "the options to pass to Phoenix.HTML.Form.options_for_select/2"
  attr :multiple, :boolean, default: false, doc: "the multiple flag for select inputs"
  attr :description, :string, default: nil, doc: "the help description for the input"

  attr :rest, :global,
    include: ~w(accept autocomplete capture cols disabled form list max maxlength min minlength
                multiple pattern placeholder readonly required rows size step class)

  slot :checkbox_label, required: false
  slot :label_button, required: false

  def input(%{field: %Phoenix.HTML.FormField{}} = assigns) do
    prepare_assign(assigns)
    |> input()
  end

  def input(%{type: "checkbox"} = assigns) do
    assigns =
      assign_new(assigns, :checked, fn ->
        Phoenix.HTML.Form.normalize_value("checkbox", assigns[:value])
      end)

    ~H"""
    <div class={@rest[:class]}>
      <label class="flex items-center gap-4 text-sm">
        <input type="hidden" name={@name} value="false" disabled={@rest[:disabled]} />
        <input
          type="checkbox"
          id={@id}
          name={@name}
          value="true"
          checked={@checked}
          class="border-primary text-primary bg-background size-4 rounded-sm shadow-sm checked:bg-primary focus:ring-0 dark:checked:bg-dark-checkmark dark:checked:text-primary"
          {@rest}
        />
        <%= if @checkbox_label != [] do %>
          {render_slot(@checkbox_label)}
        <% else %>
          {@label}
        <% end %>
      </label>
      <p :if={@description != nil} class="text-muted-foreground mt-2 text-sm">{@description}</p>
      <.error :for={msg <- @errors}>{msg}</.error>
    </div>
    """
  end

  def input(%{type: "select"} = assigns) do
    ~H"""
    <div class={@rest[:class]}>
      <.label for={@id} class="flex items-center justify-between">{@label}</.label>
      <select
        id={@id}
        name={@name}
        class={[
          @errors == [] && "border-input",
          "bg-background ring-offset-background mt-2 flex h-10 w-full rounded-md border py-2 pr-10 pl-3 text-sm file:border-0 file:bg-transparent file:text-sm file:font-medium placeholder:text-muted-foreground focus:border-input focus:ring-offset-background focus:ring-ring focus:outline-hidden focus:ring-2 focus:ring-offset-2 disabled:cursor-not-allowed disabled:opacity-50",
          @errors != [] && "border-destructive"
        ]}
        multiple={@multiple}
        {@rest}
      >
        <option :if={@prompt} value="">{@prompt}</option>
        {Phoenix.HTML.Form.options_for_select(@options, @value)}
      </select>
      <p :if={@description != nil} class="text-muted-foreground mt-2 text-sm">{@description}</p>
      <.error :for={msg <- @errors}>{msg}</.error>
    </div>
    """
  end

  def input(%{type: "textarea"} = assigns) do
    ~H"""
    <div class={@rest[:class]}>
      <.label for={@id} class="flex items-center justify-between">
        <span>{@label}</span>
        {render_slot(@label_button)}
      </.label>
      <textarea
        id={@id}
        name={@name}
        class={[
          @errors == [] && "border-input",
          "min-h-[10rem] bg-background ring-offset-background mt-2 flex w-full rounded-md border px-3 py-2 text-sm placeholder:text-muted-foreground focus:ring-ring focus:ring-offset-background focus:border-input focus:outline-hidden focus:ring-2 focus:ring-offset-2 disabled:cursor-not-allowed disabled:opacity-50",
          @errors != [] && "border-destructive"
        ]}
        {@rest}
      >{Phoenix.HTML.Form.normalize_value("textarea", @value)}</textarea>
      <p :if={@description != nil} class="text-muted-foreground mt-2 text-sm">{@description}</p>
      <.error :for={msg <- @errors}>{msg}</.error>
    </div>
    """
  end

  # Display in UTC
  def input(%{type: "naive-datetime-utc", value: %NaiveDateTime{} = datetime} = assigns) do
    datetime = DateTime.from_naive!(datetime, "Europe/Stockholm")

    assign(assigns, type: "datetime-local")
    |> assign(:value, datetime)
    |> input()
  end

  # All other inputs text, datetime-local, url, password, etc. are handled here...
  def input(assigns) do
    ~H"""
    <div class={@rest[:class]}>
      <.label for={@id} class="flex items-center justify-between">
        <span>{@label}</span>
        {render_slot(@label_button)}
      </.label>
      <input
        type={@type}
        name={@name}
        id={@id}
        value={normalize_value(@type, @value)}
        class={[
          "bg-background ring-offset-background mt-2 flex h-10 w-full rounded-md border px-3 py-2 text-sm file:border-0 file:bg-transparent file:text-sm file:font-medium placeholder:text-muted-foreground focus:ring-offset-background focus:border-input focus:ring-ring focus:outline-hidden focus:ring-2 focus:ring-offset-2 disabled:cursor-not-allowed disabled:opacity-50",
          @errors == [] && "border-input",
          @errors != [] && "border-destructive"
        ]}
        {@rest}
      />
      <p :if={@description != nil} class="text-muted-foreground mt-2 text-sm">{@description}</p>

      <.error :for={msg <- @errors}>{msg}</.error>
    </div>
    """
  end

  # Bilingual text input for text fields
  attr :field_en, Phoenix.HTML.FormField
  attr :field_sv, Phoenix.HTML.FormField

  attr :label, :string, default: nil

  attr :type_context, :string,
    doc: "Context for the type of the input for LLM translation, eg. event title"

  attr :type, :string,
    default: "text",
    values: ~w(text textarea)

  attr :target, :any, default: nil
  attr :class, :string, default: nil

  attr :translation, :map,
    default: %{pending: MapSet.new(), errors: %{}},
    doc:
      "state from `TikiWeb.BilingualTranslation`: pending target names and errors by target name"

  def bilingual_input(assigns) do
    assigns = assign(assigns, :translate?, TikiWeb.BilingualTranslation.enabled?())

    ~H"""
    <div class={classes(["flex flex-col gap-2", @class])}>
      <.input field={@field_sv} type={@type} label={gettext("%{label} (Swedish)", label: @label)}>
        <:label_button :if={@translate?}>
          <TikiWeb.Component.Button.button
            variant="outline"
            size="sm"
            class="h-7 gap-1 text-sm"
            type="button"
            phx-click={
              JS.focus()
              |> JS.push("generate_translation",
                value: %{
                  from_field: @field_en.field,
                  to_field: @field_sv.field,
                  from_name: @field_en.name,
                  to_name: @field_sv.name,
                  to_lang: :sv,
                  type_context: @type_context
                }
              )
            }
            phx-target={@target}
            id={"translate-#{@field_sv.id}"}
            disabled={@field_sv.name in @translation.pending}
          >
            <%= if @field_sv.name in @translation.pending do %>
              <.icon
                name="hero-arrow-path-mini"
                class="text-muted-foreground h-3.5 w-3.5 animate-spin"
              />
              {gettext("Translating...")}
            <% else %>
              <.icon name="hero-sparkles-mini" class="text-muted-foreground h-3.5 w-3.5" />
              {gettext("Generate translation")}
            <% end %>
          </TikiWeb.Component.Button.button>
        </:label_button>
      </.input>
      <.error :if={@translation.errors[@field_sv.name]}>{@translation.errors[@field_sv.name]}</.error>
      <.input field={@field_en} type={@type} label={gettext("%{label} (English)", label: @label)}>
        <:label_button :if={@translate?}>
          <TikiWeb.Component.Button.button
            variant="outline"
            size="sm"
            class="h-7 gap-1 text-sm"
            type="button"
            phx-click={
              JS.focus()
              |> JS.push("generate_translation",
                value: %{
                  from_field: @field_sv.field,
                  to_field: @field_en.field,
                  from_name: @field_sv.name,
                  to_name: @field_en.name,
                  to_lang: :en,
                  type_context: @type_context
                }
              )
            }
            phx-target={@target}
            id={"translate-#{@field_en.id}"}
            disabled={@field_en.name in @translation.pending}
          >
            <%= if @field_en.name in @translation.pending do %>
              <.icon
                name="hero-arrow-path-mini"
                class="text-muted-foreground h-3.5 w-3.5 animate-spin"
              />
              {gettext("Translating...")}
            <% else %>
              <.icon name="hero-sparkles-mini" class="text-muted-foreground h-3.5 w-3.5" />
              {gettext("Generate translation")}
            <% end %>
          </TikiWeb.Component.Button.button>
        </:label_button>
      </.input>
      <.error :if={@translation.errors[@field_en.name]}>{@translation.errors[@field_en.name]}</.error>
    </div>
    """
  end

  attr :id, :string
  attr :name, :string
  attr :rest, :global
  attr :prompt, :string, default: nil
  attr :options, :list, required: true
  attr :value, :any

  def simple_select(assigns) do
    ~H"""
    <select
      id={@id}
      name={@name}
      class="border-input bg-background ring-offset-background flex h-10 w-full rounded-md border py-2 pr-10 pl-3 text-sm file:border-0 file:bg-transparent file:text-sm file:font-medium placeholder:text-muted-foreground focus:border-input focus:ring-offset-background focus:ring-ring focus:outline-hidden focus:ring-2 focus:ring-offset-2 disabled:cursor-not-allowed disabled:opacity-50"
      {@rest}
    >
      <option :if={@prompt} value="">{@prompt}</option>
      {Phoenix.HTML.Form.options_for_select(@options, @value)}
    </select>
    """
  end

  attr :id, :any, default: nil
  attr :name, :any
  attr :value, :any

  attr :field, Phoenix.HTML.FormField,
    doc: "a form field struct retrieved from the form, for example: @form[:email]"

  attr :rest, :global,
    include: ~w(accept autocomplete capture cols disabled form list max maxlength min minlength
                multiple pattern placeholder readonly required rows size step class)

  def leading_logo_input(assigns) do
    ~H"""
    <div class={@rest[:class]}>
      <div class="relative flex w-full">
        <div class="pointer-events-none absolute inset-y-0 left-0 flex items-center pl-3">
          <.icon name="hero-magnifying-glass" class="text-muted-foreground h-5 w-5" />
        </div>
        <span class="w-full">
          <input
            type="text"
            name={@name}
            id={@id}
            value={@value}
            class="bg-background border-input ring-offset-background block h-10 w-full rounded-md border px-3 py-2 pl-10 text-sm file:border-0 file:bg-transparent file:text-sm file:font-medium placeholder:text-muted-foreground focus:border-input focus:ring-ring focus:outline-hidden focus:ring-2 focus:ring-offset-2 disabled:cursor-not-allowed disabled:opacity-50"
            {@rest}
          />
        </span>
      </div>
    </div>
    """
  end

  @doc """
  Provides a radio group input for a given form field.

  ## Examples

      <.radio_group field={@form[:tip]}>
        <:radio value="0">No Tip</:radio>
        <:radio value="10">10%</:radio>
        <:radio value="20">20%</:radio>
      </.radio_group>
  """
  attr :field, Phoenix.HTML.FormField, required: true

  slot :radio, required: true do
    attr :value, :string, required: true
    attr :class, :string
  end

  attr :rest, :global

  slot :inner_block

  def radio_group(%{field: %Phoenix.HTML.FormField{}} = assigns) do
    assigns = prepare_assign(assigns)

    ~H"""
    <div>
      <div class={@rest[:class]}>
        {render_slot(@inner_block)}
        <div
          :for={
            {%{value: value, class: class} = rad, idx} <-
              Enum.map(@radio, &Map.put_new(&1, :class, nil)) |> Enum.with_index()
          }
          class={class}
        >
          <label for={"#{@id}-#{idx}"}>{render_slot(rad)}</label>
          <input
            type="radio"
            name={@name}
            id={"#{@id}-#{idx}"}
            value={value}
            checked={to_string(@value) == to_string(value)}
            class="aspect-square border-primary text-foreground h-4 w-4 rounded-full border shadow-sm focus:ring-0 focus:ring-offset-0 disabled:cursor-not-allowed disabled:opacity-50 dark:bg-background dark:checked:bg-dark-radio"
            }
          />
        </div>
      </div>
      <.error :for={msg <- @errors}>{msg}</.error>
    </div>
    """
  end

  defp normalize_value("datetime-local", %DateTime{} = datetime) do
    datetime
    |> DateTime.shift_zone!("Europe/Stockholm")
    |> DateTime.to_string()
    |> to_form_datetime()
  end

  defp normalize_value("datetime-local", %NaiveDateTime{} = datetime) do
    datetime
    |> DateTime.from_naive!("Etc/UTC")
    |> DateTime.shift_zone!("Europe/Stockholm")
    |> DateTime.to_string()
    |> to_form_datetime()
  end

  defp normalize_value(type, value), do: Phoenix.HTML.Form.normalize_value(type, value)

  defp to_form_datetime(<<date::10-binary, ?\s, hour_minute::5-binary, _rest::binary>>) do
    {:safe, [date, ?T, hour_minute]}
  end
end
