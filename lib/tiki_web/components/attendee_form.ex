defmodule TikiWeb.Component.AttendeeForm do
  @moduledoc """
  The fields an attendee fills in for a ticket: name, email and the answers to
  the questions of the ticket's form. Used by the ticket form page and by the
  attendee details step after checkout.
  """
  use TikiWeb.Component

  import TikiWeb.Component.Input, only: [input: 1, form_input: 1]

  @doc """
  Renders the attendee fields of a response form.

  `form` is a `Phoenix.HTML.Form` built from `Tiki.Forms.change_response/3`,
  `questions` maps question ids to localized questions.
  """
  attr :form, Phoenix.HTML.Form, required: true
  attr :questions, :map, required: true
  attr :class, :string, default: nil

  def attendee_fields(assigns) do
    ~H"""
    <div class={classes(["grid grid-cols-1 gap-6 sm:grid-cols-6", @class])}>
      <.input field={@form[:attendee_name]} type="text" label={gettext("Name")} class="sm:col-span-3" />
      <.input
        field={@form[:attendee_email]}
        type="email"
        label={gettext("Email")}
        class="sm:col-span-3"
      />

      <.inputs_for :let={answer} field={@form[:answers]}>
        <% question = @questions[answer.data.question_id] %>
        <div :if={question} id={"question-#{question.id}"} class={column_width(question)}>
          <.form_input question={question} field={answer[:values]} />
          <div :if={question.description} class="text-muted-foreground mt-2 text-sm">
            {question.description}
          </div>
        </div>
      </.inputs_for>
    </div>
    """
  end

  defp column_width(%{type: :multi_select}), do: "sm:col-span-4"
  defp column_width(%{type: :text_area}), do: "sm:col-span-6"
  defp column_width(_question), do: "sm:col-span-3"
end
