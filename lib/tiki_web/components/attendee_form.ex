defmodule TikiWeb.Component.AttendeeForm do
  @moduledoc """
  The fields an attendee fills in for a ticket: name, email and the answers to
  the questions of the ticket's form. Used by the ticket form page and by the
  attendee details step after checkout.
  """
  use TikiWeb.Component

  import TikiWeb.Component.Input, only: [input: 1]
  import TikiWeb.Component.QuestionInput

  # The chapter's information handling policy, and the board to contact about it.
  @policy_url "https://styrdokument.datasektionen.se/pm/pm_informationshantering"
  @board_email "drek@datasektionen.se"

  @doc """
  Renders the attendee fields of a response form.

  `form` is a `Phoenix.HTML.Form` built from `Tiki.Forms.change_response/3`,
  `questions` maps question ids to localized questions. `stored_until` is the
  date the answers are anonymised, `contact_email` who attendees can ask about
  their data (the team's contact email).
  """
  attr :form, Phoenix.HTML.Form, required: true
  attr :questions, :map, required: true
  attr :stored_until, Date, required: true
  attr :contact_email, :string, default: nil
  attr :class, :string, default: nil

  def attendee_fields(assigns) do
    assigns = assign(assigns, policy_url: @policy_url, board_email: @board_email)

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
        <.question_input :if={question} question={question} field={answer[:values]} />
      </.inputs_for>

      <div
        :if={Enum.any?(Map.values(@questions), & &1.sensitive)}
        id="sensitive-consent"
        class="sm:col-span-6"
      >
        <.input
          field={@form[:sensitive_consent]}
          type="checkbox"
          label={
            gettext(
              "I consent to my answers to the sensitive questions being stored for the purposes stated above."
            )
          }
        />
      </div>

      <%!-- Required on every form that collects personal data, by the chapter's
      information handling policy (§3.1): who to contact, and a link to the policy. --%>
      <p id="privacy-notice" class="text-sm text-muted-foreground sm:col-span-6">
        {gettext("Information collected in this form is processed in accordance with the chapter's")}
        <a href={@policy_url} target="_blank" class="underline">
          {gettext("information handling policy")}</a>. {gettext(
          "Your answers will be anonymised on %{date}.",
          date: TikiWeb.LiveHelpers.time_to_string(@stored_until)
        )}
        <%= if @contact_email not in [nil, ""] do %>
          {gettext("Contact %{email} or the board at %{board} if you have any questions.",
            email: @contact_email,
            board: @board_email
          )}
        <% else %>
          {gettext("Contact the board at %{board} if you have any questions.", board: @board_email)}
        <% end %>
      </p>
    </div>
    """
  end
end
