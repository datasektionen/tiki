defmodule TikiWeb.Component.Copy do
  @moduledoc """
  Copying text from the server to the clipboard.

  The text is only made on click, so big or personal data isn't in the page:
  the button pushes `event` and the LiveView replies with the text.

      <.copy_button id="copy-spec" event="copy_spec" class="w-full">
        <.copy_label>{gettext("Copy spec")}</.copy_label>
      </.copy_button>

      def handle_event("copy_spec", _params, socket),
        do: {:reply, %{text: "..."}, socket}
  """
  use TikiWeb.Component

  @doc """
  A button that copies the `text` of the reply to `event`. Its content isn't
  updated after the first render, so the label can show how the copy went: put
  a `copy_label/1` in it.
  """
  attr :id, :string, required: true
  attr :event, :string, required: true, doc: "replied to with `%{text: text}`"
  attr :class, :any, default: nil
  attr :rest, :global
  slot :inner_block, required: true

  def copy_button(assigns) do
    ~H"""
    <button
      type="button"
      id={@id}
      phx-hook=".Copy"
      phx-update="ignore"
      data-event={@event}
      class={@class}
      {@rest}
    >
      {render_slot(@inner_block)}
    </button>
    <script :type={Phoenix.LiveView.ColocatedHook} name=".Copy">
      // Writes the text as a promise: Safari only allows a clipboard write
      // started by the click, and the text comes from the server after it.
      export default {
        mounted() {
          this.el.addEventListener("click", (e) => {
            // not a click away: a menu it's in stays open, to show the label
            e.stopPropagation()
            const text = new Promise((resolve, reject) =>
              this.pushEvent(this.el.dataset.event, {}, (reply) =>
                typeof reply?.text === "string" ? resolve(reply.text) : reject()
              )
            )
            this.copy(text).then(() => this.show("copied"), () => this.show("failed"))
          })
        },
        copy(text) {
          if (window.ClipboardItem && navigator.clipboard.write) {
            const blob = text.then((t) => new Blob([t], { type: "text/plain" }))
            return navigator.clipboard.write([new ClipboardItem({ "text/plain": blob })])
          }
          return text.then((t) => navigator.clipboard.writeText(t))
        },
        // shows the label of `state` for a while, if there's a copy_label
        show(state) {
          const label = this.el.querySelector("[data-copy-label]")
          const shown = this.el.querySelector(`[data-copy-${state}]`)
          if (!label || !shown) return
          label.classList.add("hidden")
          shown.classList.remove("hidden")
          clearTimeout(this.timer)
          this.timer = setTimeout(() => {
            shown.classList.add("hidden")
            label.classList.remove("hidden")
          }, 2000)
        }
      }
    </script>
    """
  end

  @doc "The label of a `copy_button/1`, \"Copied\" for a while after a copy."
  slot :inner_block, required: true

  def copy_label(assigns) do
    ~H"""
    <span data-copy-label>{render_slot(@inner_block)}</span>
    <span data-copy-copied class="hidden">{gettext("Copied")}</span>
    <span data-copy-failed class="hidden">{gettext("Couldn't copy")}</span>
    """
  end
end
