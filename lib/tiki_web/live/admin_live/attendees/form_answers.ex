defmodule TikiWeb.AdminLive.Attendees.FormAnswers do
  use TikiWeb, :live_view

  alias Tiki.Localizer

  import TikiWeb.Component.Card
  import TikiWeb.Component.Select

  def render(assigns) do
    ~H"""
    <div class="flex w-full flex-col gap-2 sm:flex-row">
      <div>
        <.card_title class="sm:col-span-6">
          {gettext("Form answers")}
        </.card_title>
        <p class="text-sm text-muted-foreground">
          {gettext(
            "Summary of all form answers, just select the form you are interested in. If you wish to export the data to a csv file, click the export button."
          )}
        </p>
      </div>

      <.link
        href={~p"/admin/events/#{@event}/attendees/form-answers/export"}
        download
        class="ml-auto h-fit w-full sm:w-auto"
      >
        <.button variant="outline" class="flex w-full flex-row items-center gap-1 sm:w-auto">
          <.icon name="hero-arrow-down-tray" class="size-4" />
          {gettext("Export all")}
        </.button>
      </.link>
    </div>

    <p
      id="anonymization-notice"
      data-anonymized={@anonymized}
      class="mt-4 flex items-center gap-2 text-sm text-muted-foreground"
    >
      <.icon name="hero-shield-check" class="size-4 shrink-0" />
      {if @anonymized,
        do:
          gettext("Answers anonymised on %{date}.",
            date: date_to_string(@event.form_answers_anonymized_at)
          ),
        else:
          gettext("Answers will be anonymised on %{date}.",
            date: date_to_string(Tiki.Forms.anonymization_date(@event))
          )}
    </p>
    <div class="mt-4 flex flex-col gap-4 lg:mt-8">
      <div
        :if={@forms != []}
        class="hidden h-10 items-center justify-center rounded-md bg-muted p-1 text-muted-foreground lg:inline-flex xl:max-w-2xl"
      >
        <button
          :for={form <- @forms}
          class={[
            "inline-flex w-full flex-row items-center justify-evenly gap-2 rounded-xs px-3 py-1.5 text-sm font-medium whitespace-nowrap ring-offset-background transition-all focus-visible:ring-2 focus-visible:ring-ring focus-visible:ring-offset-2 focus-visible:outline-hidden disabled:pointer-events-none disabled:opacity-50",
            @form.id == form.id && "bg-background text-foreground shadow-xs"
          ]}
          phx-click={JS.push("set_form", value: %{form_id: form.id})}
        >
          {form.name}
        </button>
      </div>

      <div :if={@forms != []} class="flex flex-col gap-2 lg:hidden">
        <p class="text-sm font-medium text-foreground">{gettext("Form")}</p>
        <.form for={%{}} phx-change="set_form" id="form-select-form">
          <.select
            :let={select}
            name="form_id"
            id="form-select"
            class="w-full"
            value={@form.id}
            label={@form.name}
          >
            <.select_trigger builder={select} />
            <.select_content builder={select} class="w-full">
              <.select_group>
                <.select_item :for={form <- @forms} builder={select} value={form.id} label={form.name}>
                  {form.name}
                </.select_item>
              </.select_group>
            </.select_content>
          </.select>
        </.form>
      </div>

      <p :if={@forms == []} id="no-forms" class="text-sm text-muted-foreground">
        {gettext("This event has no forms.")}
      </p>

      <div
        :for={question <- @form.questions}
        :if={@form}
        id={"question-#{question.id}"}
        class="rounded-lg border p-4 text-sm"
      >
        <span class="font-semibold">{Tiki.Forms.Question.display_name(question)}</span>
        <div class="mt-2 flex max-h-64 flex-col divide-y overflow-y-auto border-t pt-2">
          <%= if @response_counts[question.id] do %>
            <.answer_row
              :for={{answer, count} <- Enum.take(@response_counts[question.id], @shown_answers)}
              answer={answer}
              count={count}
              path={!@anonymized && attendees_path(@event, question, answer)}
            />
            <p
              :if={length(@response_counts[question.id]) > @shown_answers}
              id={"more-answers-#{question.id}"}
              class="pt-2 text-muted-foreground"
            >
              {ngettext(
                "+ 1 more answer",
                "+ %{count} more answers",
                length(@response_counts[question.id]) - @shown_answers
              )}
            </p>
          <% else %>
            <div class="flex flex-row items-center gap-2 pt-2">
              <span class="min-h-6">{gettext("No answers")}</span>
            </div>
          <% end %>
        </div>
      </div>
    </div>
    """
  end

  def mount(%{"event_id" => event_id}, _session, socket) do
    event =
      Tiki.Events.get_event!(event_id)
      |> Localizer.localize()

    with :ok <- Tiki.Policy.authorize(:event_view, socket.assigns.current_user, event) do
      forms =
        Tiki.Forms.list_forms_for_event(event_id)
        |> Localizer.localize()

      {:ok,
       assign(socket,
         # the most common; free text can have hundreds
         shown_answers: 15,
         forms: forms,
         event: event,
         anonymized: Tiki.Forms.anonymized?(event)
       )
       |> assign_breadcrumbs([
         {"Dashboard", ~p"/admin"},
         {"Events", ~p"/admin/events"},
         {event.name, ~p"/admin/events/#{event.id}"},
         {"Form answers", ~p"/admin/events/#{event.id}/attendees/form-answers"}
       ])}
    else
      {:error, :unauthorized} ->
        {:ok,
         socket
         |> put_flash(:error, gettext("You are not authorized to do that."))
         |> redirect(to: ~p"/admin")}
    end
  end

  def handle_params(%{"form" => form_id}, _uri, socket) do
    form =
      Tiki.Forms.list_responses!(form_id)
      |> Localizer.localize()

    if form.event_id != socket.assigns.event.id do
      {:noreply,
       socket
       |> put_flash(:error, gettext("Invalid form for event"))
       |> push_patch(to: ~p"/admin/events/#{socket.assigns.event.id}/attendees/form-answers")}
    else
      {:noreply, assign(socket, form: form, response_counts: Tiki.Forms.summarize(form))}
    end
  end

  def handle_params(_params, _uri, socket) do
    case socket.assigns.forms do
      [] ->
        {:noreply,
         assign(socket, form: %{id: nil, name: "", questions: []}, response_counts: %{})}

      [form | _] ->
        {:noreply,
         push_patch(socket,
           to: ~p"/admin/events/#{socket.assigns.event.id}/attendees/form-answers?form=#{form.id}"
         )}
    end
  end

  attr :answer, :string, required: true
  attr :count, :integer, required: true
  attr :path, :string, default: nil, doc: "the attendees who gave it"

  defp answer_row(assigns) do
    ~H"""
    <.link
      :if={@path}
      navigate={@path}
      class="group flex flex-row items-center gap-2 py-2 last:pb-0"
    >
      <.answer_count count={@count} />
      <span class="group-hover:underline">{@answer}</span>
      <.icon
        name="hero-arrow-right-mini"
        class="size-4 text-muted-foreground opacity-0 group-hover:opacity-100"
      />
    </.link>
    <div :if={!@path} class="flex flex-row items-center gap-2 py-2 last:pb-0">
      <.answer_count count={@count} />
      <span>{@answer}</span>
    </div>
    """
  end

  defp answer_count(assigns) do
    ~H"""
    <div class="flex min-h-6 min-w-6 items-center justify-center rounded-full bg-accent font-medium">
      {@count}
    </div>
    """
  end

  # The attendee list filtered on an answer as shown here: an option's label
  # back to its id, other answers (free text, "Other") as their text. Not for a
  # checkbox: "No" isn't stored. Nor once anonymised: the answers aren't linked to
  # tickets any more.
  defp attendees_path(_event, %{type: :checkbox}, _answer), do: nil

  defp attendees_path(event, question, answer) do
    value =
      case Enum.find(question.options, &(&1.label == answer)) do
        nil -> answer
        option -> option.id
      end

    ~p"/admin/events/#{event}/attendees?#{%{answer: %{question.id => [value]}}}"
  end

  def handle_event("set_form", %{"form_id" => form_id}, socket) do
    {:noreply,
     push_patch(socket,
       to: ~p"/admin/events/#{socket.assigns.event.id}/attendees/form-answers?form=#{form_id}"
     )}
  end
end
