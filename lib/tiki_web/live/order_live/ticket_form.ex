defmodule TikiWeb.OrderLive.TicketForm do
  use TikiWeb, :live_view

  alias Tiki.Orders
  alias Tiki.Forms
  alias Tiki.Localizer

  @impl Phoenix.LiveView
  def render(assigns) do
    ~H"""
    <div>
      <.back navigate={@return_to}>
        {gettext("Back")}
      </.back>
    </div>
    <div class="mt-4 space-y-8">
      <div>
        <h2 class="font-semibold">{gettext("Fill in ticket information")}</h2>
        <p class="text-muted-foreground text-sm">
          {gettext("We need some information from you to help us organize the event.")}
        </p>
      </div>
      <.form
        for={@response_form}
        id="ticket-form"
        phx-submit="save"
        phx-change="validate"
        class="w-full"
      >
        <div class="border-border mt-4 grid grid-cols-1 gap-6 border-b pb-8 sm:grid-cols-6">
          <.input
            field={@response_form[:attendee_name]}
            type="text"
            label={gettext("Name")}
            class="sm:col-span-3"
          />
          <.input
            field={@response_form[:attendee_email]}
            type="email"
            label={gettext("Email")}
            class="sm:col-span-3"
          />

          <.inputs_for :let={answer} field={@response_form[:answers]}>
            <% question = @questions[answer.data.question_id] %>
            <div :if={question} id={"question-#{question.id}"} class={styling_for_question(question)}>
              <.form_input question={question} field={answer[:values]} />
              <div :if={question.description} class="text-muted-foreground mt-2 text-sm">
                {question.description}
              </div>
            </div>
          </.inputs_for>
        </div>
        <div class="mt-4 flex flex-row justify-end">
          <.button phx-disable-with={gettext("Saving...")}>
            {gettext("Save")}
          </.button>
        </div>
      </.form>
    </div>
    """
  end

  @impl Phoenix.LiveView
  def mount(%{"id" => id} = params, _session, socket) do
    ticket =
      Orders.get_ticket!(id)
      |> Map.update!(:ticket_type, &Localizer.localize/1)

    # A response always belongs to the form it was answered on.
    {form, response} = Forms.form_and_response(ticket)

    response =
      if response.id do
        response
      else
        %{
          response
          | attendee_name: ticket.order.user.full_name,
            attendee_email: ticket.order.user.email
        }
      end

    questions =
      form.questions
      |> Localizer.localize()
      |> Map.new(&{&1.id, &1})

    {:ok,
     assign(socket, :ticket, ticket)
     |> assign(return_to: params["return_to"] || ~p"/orders/#{ticket.order_id}")
     |> assign(form: form, response: response, questions: questions)
     |> assign_form(Forms.change_response(form, response))}
  end

  @impl true
  def handle_event("validate", %{"form_response" => response_params}, socket) do
    changeset =
      Forms.change_response(socket.assigns.form, socket.assigns.response, response_params)
      |> Map.put(:action, :validate)

    {:noreply, assign_form(socket, changeset)}
  end

  def handle_event("save", %{"form_response" => response_params}, socket) do
    case Forms.save_response(socket.assigns.ticket, response_params) do
      {:ok, _response} ->
        {:noreply,
         put_flash(socket, :info, gettext("Saved response"))
         |> push_navigate(to: socket.assigns.return_to)}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign_form(socket, changeset)}
    end
  end

  defp assign_form(socket, %Ecto.Changeset{} = changeset) do
    assign(socket, :response_form, to_form(changeset, as: :form_response))
  end

  defp styling_for_question(%{type: :multi_select}), do: "sm:col-span-4"
  defp styling_for_question(%{type: :select}), do: "sm:col-span-3"
  defp styling_for_question(%{type: :text_area}), do: "sm:col-span-6"
  defp styling_for_question(%{type: :text}), do: "sm:col-span-3"
  defp styling_for_question(%{type: :email}), do: "sm:col-span-3"
end
