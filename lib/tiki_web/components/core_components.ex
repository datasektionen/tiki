defmodule TikiWeb.CoreComponents do
  @moduledoc """
  Provides core UI components.

  At first glance, this module may seem daunting, but its goal is to provide
  core building blocks for your application, such as tables, forms, and
  inputs. The components consist mostly of markup and are well-documented
  with doc strings and declarative assigns. You may customize and style
  them in any way you want, based on your application growth and needs.

  The default components use Tailwind CSS, a utility-first CSS framework.
  See the [Tailwind CSS documentation](https://tailwindcss.com) to learn
  how to customize them or feel free to swap in another framework altogether.

  Icons are provided by [heroicons](https://heroicons.com). See `icon/1` for usage.
  """
  use Phoenix.Component
  use Gettext, backend: TikiWeb.Gettext

  alias Phoenix.LiveView.JS

  @doc """
  Renders flash notices.

  ## Examples

      <.flash kind={:info} flash={@flash} />
      <.flash kind={:info} phx-mounted={show("#flash")}>Welcome Back!</.flash>
  """
  attr :id, :string, doc: "the optional id of flash container"
  attr :flash, :map, default: %{}, doc: "the map of flash messages to display"
  attr :title, :string, default: nil
  attr :kind, :atom, values: [:info, :error], doc: "used for styling and flash lookup"
  attr :rest, :global, doc: "the arbitrary HTML attributes to add to the flash container"

  slot :inner_block, doc: "the optional inner block that renders the flash message"

  def flash(assigns) do
    assigns = assign_new(assigns, :id, fn -> "flash-#{assigns.kind}" end)

    ~H"""
    <div
      :if={msg = render_slot(@inner_block) || Phoenix.Flash.get(@flash, @kind)}
      id={@id}
      phx-click={JS.push("lv:clear-flash", value: %{key: @kind}) |> hide("##{@id}")}
      role="alert"
      class={[
        "z-100 fixed top-2 right-2 mr-2 w-80 rounded-lg p-3 shadow-md sm:w-96",
        @kind == :info && "text-primary animate-flash-success",
        @kind == :error && "text-primary animate-flash-error"
      ]}
      {@rest}
    >
      <div class="flex flex-row items-start gap-2 leading-none tracking-tight">
        <.icon :if={@kind == :info} name="hero-check-circle-mini" class="text-success size-4" />
        <.icon :if={@kind == :error} name="hero-exclamation-triangle-mini" class="text-error size-4" />

        <div class="flex flex-col">
          <div :if={@title} class="mb-1 font-medium leading-none tracking-tight">{@title}</div>
          <div class="text-sm">
            {msg}
          </div>
        </div>
        <button type="button" class="ml-auto cursor-pointer" aria-label={gettext("close")}>
          <.icon name="hero-x-mark-solid" class="h-5 w-5 opacity-40 group-hover:opacity-70" />
        </button>
      </div>
    </div>
    """
  end

  @doc """
  Shows the flash group with standard titles and content.

  ## Examples

      <.flash_group flash={@flash} />
  """
  attr :flash, :map, required: true, doc: "the map of flash messages"
  attr :id, :string, default: "flash-group", doc: "the optional id of flash container"

  def flash_group(assigns) do
    ~H"""
    <div id={@id}>
      <.flash kind={:info} title={gettext("Success!")} flash={@flash} />
      <.flash kind={:error} title={gettext("Error!")} flash={@flash} />
      <.flash
        id="client-error"
        kind={:error}
        title={gettext("We can't find the internet")}
        phx-disconnected={show(".phx-client-error #client-error")}
        phx-connected={hide("#client-error")}
        hidden
      >
        {gettext("Attempting to reconnect")}
        <.icon name="hero-arrow-path" class="ml-1 h-3 w-3 motion-safe:animate-spin" />
      </.flash>

      <.flash
        id="server-error"
        kind={:error}
        title={gettext("Something went wrong!")}
        phx-disconnected={show(".phx-server-error #server-error")}
        phx-connected={hide("#server-error")}
        hidden
      >
        {gettext("Hang in there while we get back on track")}
        <.icon name="hero-arrow-path" class="ml-1 h-3 w-3 motion-safe:animate-spin" />
      </.flash>
    </div>
    """
  end

  @doc """
  Renders a simple form.

  ## Examples

      <.simple_form for={@form} phx-change="validate" phx-submit="save">
        <.input field={@form[:email]} label="Email"/>
        <.input field={@form[:username]} label="Username" />
        <:actions>
          <.button>Save</.button>
        </:actions>
      </.simple_form>
  """
  attr :for, :any, required: true, doc: "the data structure for the form"
  attr :as, :any, default: nil, doc: "the server side parameter to collect all input under"

  attr :rest, :global,
    include: ~w(autocomplete name rel action enctype method novalidate target multipart),
    doc: "the arbitrary HTML attributes to apply to the form tag"

  slot :inner_block, required: true
  slot :actions, doc: "the slot for form actions, such as a submit button"

  def simple_form(assigns) do
    ~H"""
    <.form :let={f} for={@for} as={@as} {@rest}>
      <div class="bg-background mt-6 space-y-4">
        {render_slot(@inner_block, f)}
        <div :for={action <- @actions} class="mt-2 flex items-center justify-between gap-6">
          {render_slot(action, f)}
        </div>
      </div>
    </.form>
    """
  end

  @doc """
  Renders a label.
  """
  attr :for, :string, default: nil
  slot :inner_block, required: true

  def label(assigns) do
    ~H"""
    <label for={@for} class="text-foreground block text-sm font-semibold leading-6">
      {render_slot(@inner_block)}
    </label>
    """
  end

  @doc """
  Generates a generic error message.
  """
  slot :inner_block, required: true

  def error(assigns) do
    ~H"""
    <p class="mt-3 flex gap-3 text-sm leading-6 text-rose-600">
      <.icon name="hero-exclamation-circle-mini" class="mt-0.5 h-5 w-5 flex-none" />
      {render_slot(@inner_block)}
    </p>
    """
  end

  @doc """
  Renders a header with title.
  """
  attr :class, :string, default: nil

  slot :inner_block, required: true
  slot :subtitle
  slot :actions

  def header(assigns) do
    ~H"""
    <header class={["pb-4", @actions != [] && "flex items-center justify-between gap-6", @class]}>
      <div class="flex w-full flex-col gap-2">
        <div class="contents sm:flex sm:flex-row sm:items-center sm:justify-between">
          <h1 class="text-2xl font-semibold leading-none tracking-tight">
            {render_slot(@inner_block)}
          </h1>
          <div
            :if={@actions != []}
            class="order-last mt-1 flex-none self-end sm:order-none sm:mt-0 sm:self-auto"
          >
            {render_slot(@actions)}
          </div>
        </div>

        <p :if={@subtitle != []} class="text-muted-foreground text-sm">
          {render_slot(@subtitle)}
        </p>
      </div>
    </header>
    """
  end

  @doc """
  Renders a data list.

  ## Examples

      <.list>
        <:item title="Title">{@post.title}</:item>
        <:item title="Views">{@post.views}</:item>
      </.list>
  """
  slot :item, required: true do
    attr :title, :string, required: true
  end

  def list(assigns) do
    ~H"""
    <div class="mt-14">
      <dl class="divide-accent -my-4 divide-y">
        <div :for={item <- @item} class="flex gap-4 py-4 text-sm leading-6 sm:gap-8">
          <dt class="text-muted-foreground w-1/4 flex-none">{item.title}</dt>
          <dd class="text-foreground">{render_slot(item)}</dd>
        </div>
      </dl>
    </div>
    """
  end

  @doc """
  Renders a back navigation link.

  ## Examples

      <.back navigate={~p"/posts"}>Back to posts</.back>
  """
  attr :navigate, :any, required: true
  slot :inner_block, required: true

  def back(assigns) do
    ~H"""
    <div>
      <.link
        navigate={@navigate}
        class="text-foreground text-sm font-semibold leading-6 hover:foreground/80"
      >
        <span aria-hidden="true">&larr; </span> {render_slot(@inner_block)}
      </.link>
    </div>
    """
  end

  @doc """
  Renders a [Heroicon](https://heroicons.com).

  Heroicons come in three styles – outline, solid, and mini.
  By default, the outline style is used, but solid and mini may
  be applied by using the `-solid` and `-mini` suffix.

  You can customize the size and colors of the icons by setting
  width, height, and background color classes.

  Icons are extracted from the `deps/heroicons` directory and bundled within
  your compiled app.css by the plugin in your `assets/tailwind.config.js`.

  ## Examples

      <.icon name="hero-x-mark-solid" />
      <.icon name="hero-arrow-path" class="ml-1 w-3 h-3 motion-safe:animate-spin" />
  """
  attr :name, :string, required: true
  attr :class, :string, default: nil

  def icon(%{name: "hero-" <> _} = assigns) do
    ~H"""
    <span class={[@name, @class]} />
    """
  end

  @doc """
  Renders a payment method logo.

  ## Examples

      <.payment_method_logo name="paymentlogo-mastercard" />
      <.payment_method_logo name="paymentlogo-visa" />
      <.payment_method_logo name="paymentlogo-american-express" />
      <.payment_method_logo name="swish" />


  """
  attr :name, :string, required: true
  attr :class, :string, default: nil

  def payment_method_logo(%{name: "paymentlogo-" <> _} = assigns) do
    ~H"""
    <span class={[@name, @class]} title="Payment logo: Datatrans, CC BY-SA 4.0" />
    """
  end

  attr :id, :string, default: nil
  attr :class, :string, default: nil

  def spinner(assigns) do
    ~H"""
    <svg
      id={@id}
      class={["animate-spin", @class]}
      xmlns="http://www.w3.org/2000/svg"
      fill="none"
      viewBox="0 0 24 24"
    >
      <circle class="opacity-25" cx="12" cy="12" r="10" stroke="currentColor" stroke-width="4">
      </circle>
      <path
        class="opacity-75"
        fill="currentColor"
        d="M4 12a8 8 0 018-8V0C5.373 0 0 5.373 0 12h4zm2 5.291A7.962 7.962 0 014 12H0c0 3.042 1.135 5.824 3 7.938l3-2.647z"
      >
      </path>
    </svg>
    """
  end

  attr :data, :string, required: true
  attr :size, :integer, default: 100
  attr :rest, :global

  def svg_qr(assigns) do
    ~H"""
    <div {@rest}>
      {Phoenix.HTML.raw(
        EQRCode.encode(@data)
        |> EQRCode.svg(
          color: "var(--color-foreground)",
          viewbox: true,
          background_color: :transparent
        )
      )}
    </div>
    """
  end

  attr :label, :string, required: true
  attr :upload, :any, required: true

  attr :field, Phoenix.HTML.FormField,
    required: true,
    doc: "the form field holding the current image path, for showing and clearing it"

  def image_upload(assigns) do
    ~H"""
    <.label for={@upload.ref}>{@label}</.label>
    <input type="hidden" id={@field.id} name={@field.name} value={@field.value} />
    <div
      :if={@field.value not in [nil, ""] && @upload.entries == []}
      id={"#{@field.id}-current"}
      class="mt-2 flex items-center gap-3"
    >
      <img
        src={TikiWeb.LiveHelpers.image_url(@field.value, width: 200)}
        alt={gettext("Current image")}
        class="max-h-16 rounded-md"
      />
      <TikiWeb.Component.Button.button
        type="button"
        variant="outline"
        size="sm"
        phx-click={
          JS.set_attribute({"value", ""}, to: "##{@field.id}")
          |> JS.dispatch("input", to: "##{@field.id}")
        }
      >
        <.icon name="hero-trash" class="size-4 mr-1" />
        {gettext("Remove image")}
      </TikiWeb.Component.Button.button>
    </div>
    <div class="border-border mt-2 flex justify-center rounded-lg border border-dashed p-6">
      <div :if={@upload.entries == []} class="text-center" phx-drop-target={@upload.ref}>
        <.icon name="hero-photo-solid" class="size-12 text-muted-foreground/20" />
        <div class="text-sm/6 text-muted-foreground mt-4 flex">
          <.label for={@upload.ref}>
            <span>{gettext("Upload a file")}</span>
          </.label>
          <p class="pl-1">
            {gettext("or drag and drop")}
          </p>
        </div>
        <p class="text-xs/5 text-muted-foreground">
          {gettext("Accepts")} {@upload.accept} {gettext("up to")}
          {div(@upload.max_file_size, 1_000_000)} MB
        </p>
      </div>
      <.live_file_input upload={@upload} class="sr-only" />
      <div :for={entry <- @upload.entries} class="flex w-full flex-row gap-2">
        <.live_img_preview entry={entry} class="max-h-16 rounded-md" />
        <div>
          <span class="text-foreground text-sm font-semibold">{entry.client_name}</span>
          <div class="text-muted-foreground text-sm">
            {entry.progress}%
            <.link :if={entry.done?} href={Tiki.S3.presign_url(entry.uuid)}>
              {gettext("uploaded")}
            </.link>
          </div>
        </div>
      </div>
    </div>
    """
  end

  ## JS Commands

  def show(js \\ %JS{}, selector) do
    JS.show(js,
      to: selector,
      time: 300,
      transition:
        {"transition-all ease-out duration-300",
         "opacity-0 translate-y-4 sm:translate-y-0 sm:scale-95",
         "opacity-100 translate-y-0 sm:scale-100"}
    )
  end

  def hide(js \\ %JS{}, selector) do
    JS.hide(js,
      to: selector,
      time: 200,
      transition:
        {"transition-all ease-in duration-200", "opacity-100 translate-y-0 sm:scale-100",
         "opacity-0 translate-y-4 sm:translate-y-0 sm:scale-95"}
    )
  end

  @doc """
  Translates an error message using gettext.
  """
  def translate_error({msg, opts}) do
    # When using gettext, we typically pass the strings we want
    # to translate as a static argument:
    #
    #     # Translate the number of files with plural rules
    #     dngettext("errors", "1 file", "%{count} files", count)
    #
    # However the error messages in our forms and APIs are generated
    # dynamically, so we need to translate them by calling Gettext
    # with our gettext backend as first argument. Translations are
    # available in the errors.po file (as we use the "errors" domain).
    if count = opts[:count] do
      Gettext.dngettext(TikiWeb.Gettext, "errors", msg, msg, count, opts)
    else
      Gettext.dgettext(TikiWeb.Gettext, "errors", msg, opts)
    end
  end

  @doc """
  Translates the errors for a field from a keyword list of errors.
  """
  def translate_errors(errors, field) when is_list(errors) do
    for {^field, {msg, opts}} <- errors, do: translate_error({msg, opts})
  end

  def translate_errors(errors) when is_list(errors) do
    for {_, {msg, opts}} <- errors, do: translate_error({msg, opts})
  end
end
