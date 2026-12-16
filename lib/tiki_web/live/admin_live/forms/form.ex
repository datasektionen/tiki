defmodule TikiWeb.AdminLive.Forms.Form do
  use TikiWeb, :live_view

  import TikiWeb.Component.Card

  alias Tiki.Forms
  alias Tiki.Forms.Question
  alias TikiWeb.FieldLabels
  alias Tiki.Localizer

  alias TikiWeb.BilingualTranslation

  @impl Phoenix.LiveView
  def render(assigns) do
    ~H"""
    <.simple_form for={@client_form} id="form-form" phx-change="validate" phx-submit="save">
      <.input field={@client_form[:name]} type="text" label={gettext("Name")} />
      <.bilingual_input
        field_en={@client_form[:description]}
        field_sv={@client_form[:description_sv]}
        type="text"
        label={gettext("Description")}
        type_context="form description"
        translation={@translation}
      />

      <h2 class="pt-4 text-lg font-semibold">{gettext("Questions")}</h2>

      <.inputs_for :let={f_nested} field={@client_form[:questions]}>
        <.card id={"question-#{f_nested.index}"}>
          <input type="hidden" name="form[questions_sort][]" value={f_nested.index} />

          <%!-- Card header: question number + card-level actions --%>
          <.card_header class="bg-muted flex-row items-center justify-between space-y-0 rounded-t-xl border-b px-4 py-2">
            <.card_title class="text-sm/6">
              {gettext("Question %{number}", number: f_nested.index + 1)}
            </.card_title>

            <div class="flex items-center gap-1">
              <.button
                type="button"
                variant="ghost"
                size="icon"
                title={gettext("Move up")}
                aria-label={gettext("Move up")}
                id={"move-question-up-#{f_nested.index}"}
                name="form[questions_move]"
                value={"#{f_nested.index}:up"}
                phx-click={JS.dispatch("change")}
                disabled={f_nested.index == 0}
              >
                <.icon name="hero-arrow-up" class="size-4" />
              </.button>
              <.button
                type="button"
                variant="ghost"
                size="icon"
                title={gettext("Move down")}
                aria-label={gettext("Move down")}
                id={"move-question-down-#{f_nested.index}"}
                name="form[questions_move]"
                value={"#{f_nested.index}:down"}
                phx-click={JS.dispatch("change")}
                disabled={f_nested.index >= @question_count - 1}
              >
                <.icon name="hero-arrow-down" class="size-4" />
              </.button>

              <span class="bg-border mx-1 h-4 w-px" />

              <.button
                type="button"
                variant="ghost"
                size="icon"
                title={gettext("Remove question")}
                aria-label={gettext("Remove question")}
                id={"remove-question-#{f_nested.index}"}
                name="form[questions_drop][]"
                value={f_nested.index}
                phx-click={JS.dispatch("change")}
                data-confirm={
                  f_nested.data.id &&
                    gettext(
                      "Remove this question? It will be hidden from the form. Existing answers are kept."
                    )
                }
              >
                <.icon name="hero-trash" class="size-4" />
              </.button>
            </div>
          </.card_header>

          <%!-- Card body: type first, since it decides which fields follow --%>
          <.card_content class="space-y-5 p-4">
            <.input
              class="sm:w-1/2"
              field={f_nested[:type]}
              type="select"
              label={FieldLabels.label(Question, :type)}
              options={FieldLabels.options(Question, :type)}
            />

            <.bilingual_input
              field_en={f_nested[:name]}
              field_sv={f_nested[:name_sv]}
              type="text"
              label={FieldLabels.label(Question, :name)}
              type_context="form question"
              translation={@translation}
            />

            <.bilingual_input
              field_en={f_nested[:description]}
              field_sv={f_nested[:description_sv]}
              type="text"
              label={gettext("Description")}
              type_context="form question description"
              translation={@translation}
            />

            <div
              :if={select?(f_nested[:type])}
              class="bg-muted/50 space-y-2 rounded-md border p-4"
              id={"options-#{f_nested.index}"}
            >
              <.label>{gettext("Options")}</.label>

              <div class="text-muted-foreground flex gap-2 text-xs font-medium">
                <span class="flex-1">{gettext("Swedish")}</span>
                <span class="flex-1">{gettext("English")}</span>
                <span class="w-9"></span>
              </div>

              <%!-- Archived options stay on the question (answers show their label) but are
                   neither shown nor posted here: posting an option's id would un-archive it.
                   So inputs_for's hidden id inputs are rendered only for active options. --%>
              <.inputs_for :let={opt} field={f_nested[:options]} skip_hidden>
                <div :if={is_nil(opt[:archived_at].value)} class="flex items-start gap-2">
                  <%!-- What inputs_for renders without skip_hidden (id, _persistent_id) --%>
                  <input
                    :for={{name, value} <- opt.hidden}
                    type="hidden"
                    name={Phoenix.HTML.Form.input_name(opt, name)}
                    value={value}
                  />
                  <input
                    type="hidden"
                    name={"form[questions][#{f_nested.index}][options_sort][]"}
                    value={opt.index}
                  />
                  <.input
                    class="flex-1"
                    type="text"
                    field={opt[:label_sv]}
                    placeholder={gettext("Swedish")}
                  />
                  <.input
                    class="flex-1"
                    type="text"
                    field={opt[:label]}
                    placeholder={gettext("English")}
                  />
                  <.button
                    type="button"
                    variant="ghost"
                    size="icon"
                    class="mt-2 shrink-0"
                    title={gettext("Remove option")}
                    aria-label={gettext("Remove option")}
                    id={"remove-option-#{f_nested.index}-#{opt.index}"}
                    name={"form[questions][#{f_nested.index}][options_drop][]"}
                    value={opt.index}
                    phx-click={JS.dispatch("change")}
                  >
                    <.icon name="hero-x-mark" class="size-4" />
                  </.button>
                </div>
              </.inputs_for>

              <.button
                type="button"
                variant="outline"
                size="sm"
                class="gap-1"
                name={"form[questions][#{f_nested.index}][options_sort][]"}
                value="new"
                phx-click={JS.dispatch("change")}
                id={"add-option-#{f_nested.index}"}
              >
                <.icon name="hero-plus" class="size-4" />{gettext("New option")}
              </.button>

              <div class="border-t pt-3">
                <.input
                  field={f_nested[:allow_other]}
                  type="checkbox"
                  label={FieldLabels.label(Question, :allow_other)}
                />
              </div>

              <div :if={f_nested[:options].errors != []}>
                <.error :for={error <- f_nested[:options].errors}>{translate_error(error)}</.error>
              </div>
            </div>

            <div
              :if={checked?(f_nested[:sensitive])}
              class="bg-muted/50 space-y-3 rounded-md border p-4"
              id={"sensitive-#{f_nested.index}"}
            >
              <p class="text-muted-foreground text-sm">
                {gettext(
                  "Because this question asks for sensitive information, GDPR requires that attendees are told why you collect it."
                )}
              </p>
              <.bilingual_input
                field_en={f_nested[:purpose]}
                field_sv={f_nested[:purpose_sv]}
                type="text"
                label={FieldLabels.label(Question, :purpose)}
                type_context="purpose of collecting a sensitive form answer"
                translation={@translation}
              />
            </div>
          </.card_content>

          <%!-- Card footer: settings that apply to every question type --%>
          <.card_footer class="justify-end gap-6 border-t p-4 py-3">
            <.input
              field={f_nested[:sensitive]}
              type="checkbox"
              label={FieldLabels.label(Question, :sensitive)}
            />
            <%= if checked?(f_nested[:sensitive]) do %>
              <.hint
                align="end"
                text={gettext("Under GDPR, sensitive questions can't be required.")}
              >
                <.input
                  field={f_nested[:required]}
                  type="checkbox"
                  label={FieldLabels.label(Question, :required)}
                  disabled
                  class="cursor-not-allowed opacity-50"
                />
              </.hint>
            <% else %>
              <.input
                field={f_nested[:required]}
                type="checkbox"
                label={FieldLabels.label(Question, :required)}
              />
            <% end %>
          </.card_footer>
        </.card>
      </.inputs_for>

      <.button
        type="button"
        variant="outline"
        id="add-question"
        class="w-full gap-1"
        name="form[questions_sort][]"
        value="new"
        phx-click={JS.dispatch("change")}
      >
        <.icon name="hero-plus" class="size-4" />{gettext("New question")}
      </.button>

      <div class="flex flex-wrap items-center gap-2">
        <span class="text-muted-foreground text-sm">{gettext("Add common questions:")}</span>
        <.button
          :for={preset <- Tiki.Forms.Presets.list()}
          type="button"
          variant="outline"
          size="sm"
          id={"add-preset-#{preset.id}"}
          class="gap-1"
          phx-click="add_preset"
          phx-value-id={preset.id}
        >
          <.icon name="hero-plus" class="size-4" />{preset.name}
        </.button>
      </div>

      <:actions>
        <.button phx-disable-with={gettext("Saving...")}>
          {gettext("Save form")}
        </.button>
      </:actions>
    </.simple_form>
    """
  end

  @impl Phoenix.LiveView
  def mount(%{"event_id" => event_id} = params, _session, socket) do
    event =
      Tiki.Events.get_event!(event_id)
      |> Localizer.localize()

    with :ok <- Tiki.Policy.authorize(:event_manage, socket.assigns.current_user, event) do
      {:ok,
       socket
       |> assign(:event, event)
       |> BilingualTranslation.init()
       |> apply_action(socket.assigns.live_action, params)}
    else
      {:error, :unauthorized} ->
        {:ok,
         socket
         |> put_flash(:error, gettext("You are not authorized to do that."))
         |> redirect(to: ~p"/admin/events/#{event}/forms")}
    end
  end

  defp apply_action(socket, :edit, %{"form_id" => form_id}) do
    form = Forms.get_active_form!(form_id)
    changeset = Forms.change_form(form)
    %{event: event} = socket.assigns

    if event.id == form.event_id do
      socket
      |> assign(:form, form)
      |> assign_form(changeset)
      |> assign_breadcrumbs([
        {"Dashboard", ~p"/admin"},
        {"Events", ~p"/admin/events"},
        {event.name, ~p"/admin/events/#{event}"},
        {"Forms", ~p"/admin/events/#{event}/forms"},
        {form.name, ~p"/admin/events/#{event}/forms/#{form.id}/edit"}
      ])
    else
      socket
      |> put_flash(:error, gettext("You are not authorized to do that."))
      |> redirect(to: ~p"/admin")
    end
  end

  defp apply_action(socket, :new, _) do
    form = %Forms.Form{questions: []}

    changeset = Forms.change_form(form)
    %{event: event} = socket.assigns

    socket
    |> assign(:form, form)
    |> assign_form(changeset)
    |> assign_breadcrumbs([
      {"Dashboard", ~p"/admin"},
      {"Events", ~p"/admin/events"},
      {event.name, ~p"/admin/events/#{event}"},
      {"Forms", ~p"/admin/events/#{event}/forms"},
      {"New", ~p"/admin/events/#{event}/forms/new"}
    ])
  end

  @impl Phoenix.LiveView
  def handle_event("validate", %{"form" => params}, socket) do
    {:noreply, validate(socket, params |> move_question() |> unrequire_sensitive())}
  end

  def handle_event("save", %{"form" => params}, socket) do
    save_form(socket, socket.assigns.live_action, unrequire_sensitive(params))
  end

  def handle_event("add_preset", %{"id" => id}, socket) do
    preset = Enum.find(Tiki.Forms.Presets.list(), &(&1.id == id))
    {:noreply, validate(socket, add_questions(current_params(socket), preset.questions))}
  end

  def handle_event("generate_translation", params, socket) do
    {:noreply, BilingualTranslation.start(socket, params, current_params(socket))}
  end

  @impl Phoenix.LiveView
  def handle_async({:translation, _} = key, result, socket) do
    {:noreply,
     BilingualTranslation.finish(socket, key, result, current_params(socket), &validate/2)}
  end

  defp validate(socket, params) do
    changeset =
      socket.assigns.form
      |> Forms.change_form(params)
      |> Map.put(:action, :validate)

    assign_form(socket, changeset)
  end

  # Params for the form as it is currently rendered. Built from the changeset, so
  # question and option keys match the rendered input names ("form[questions][2]...").
  # Blank fields are marked unused so a re-validation doesn't light up errors on
  # fields the user hasn't filled in yet.
  defp current_params(socket) do
    form = Ecto.Changeset.apply_changes(socket.assigns.client_form.source)

    form
    |> Map.take([:name, :description, :description_sv])
    |> to_params()
    |> Map.put("questions", indexed(form.questions, &question_params/1))
  end

  defp question_params(question) do
    question
    |> Map.take([
      :id,
      :name,
      :name_sv,
      :description,
      :description_sv,
      :type,
      :required,
      :allow_other,
      :sensitive,
      :purpose,
      :purpose_sv
    ])
    |> to_params()
    |> Map.put("options", option_params_by_index(question.options))
  end

  # Archived options are left out, as in the rendered form (posting one would
  # un-archive it). The others keep their index, which the rendered inputs use too.
  defp option_params_by_index(options) do
    for {option, i} <- Enum.with_index(options), is_nil(option.archived_at), into: %{} do
      {Integer.to_string(i), option_params(option)}
    end
  end

  defp option_params(option) do
    option |> Map.take([:id, :label, :label_sv]) |> to_params()
  end

  defp indexed(items, fun) do
    items
    |> Enum.with_index(fn item, i -> {Integer.to_string(i), fun.(item)} end)
    |> Map.new()
  end

  defp to_params(map) do
    Enum.reduce(map, %{}, fn {key, value}, acc ->
      key = Atom.to_string(key)

      value =
        if is_atom(value) and not is_boolean(value) and value != nil,
          do: to_string(value),
          else: value

      acc = Map.put(acc, key, value)

      if blank?(value) and key != "id", do: Map.put(acc, "_unused_" <> key, ""), else: acc
    end)
  end

  defp blank?(value), do: value in [nil, ""] or (is_binary(value) and String.trim(value) == "")

  # The up/down buttons dispatch a form change carrying "questions_move" => "<index>:<up|down>".
  # Swapping two entries of the questions_sort list reorders the questions;
  # Form.changeset assigns positions from that order.
  defp move_question(%{"questions_move" => move} = params) do
    params = Map.delete(params, "questions_move")
    sort = Map.get(params, "questions_sort", [])

    with [index, dir] <- String.split(move, ":"),
         {i, ""} <- Integer.parse(index),
         j = if(dir == "up", do: i - 1, else: i + 1),
         true <- i in 0..(length(sort) - 1)//1 and j in 0..(length(sort) - 1)//1 do
      a = Enum.at(sort, i)
      b = Enum.at(sort, j)
      Map.put(params, "questions_sort", sort |> List.replace_at(i, b) |> List.replace_at(j, a))
    else
      _ -> params
    end
  end

  defp move_question(params), do: params

  # Appends questions after the existing ones (indices continue from the end).
  defp add_questions(params, questions) do
    existing = Map.get(params, "questions", %{})

    added =
      questions
      |> Enum.with_index(map_size(existing))
      |> Map.new(fn {question, i} -> {Integer.to_string(i), question} end)

    Map.put(params, "questions", Map.merge(existing, added))
  end

  # A sensitive question can't be required. The required checkbox is disabled (and
  # posts nothing) once a question is sensitive, so untick it here.
  defp unrequire_sensitive(%{"questions" => questions} = params) do
    questions =
      Map.new(questions, fn
        {i, %{"sensitive" => "true"} = question} -> {i, Map.put(question, "required", "false")}
        other -> other
      end)

    %{params | "questions" => questions}
  end

  defp unrequire_sensitive(params), do: params

  defp save_form(socket, :new, form_params) do
    case Forms.create_form(socket.assigns.current_scope, socket.assigns.event, form_params) do
      {:ok, form} ->
        {:noreply,
         socket
         |> put_flash(:info, gettext("Form created successfully"))
         |> push_navigate(to: return_path(form))}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign_form(socket, changeset)}

      {:error, :unauthorized} ->
        {:noreply, put_flash(socket, :error, gettext("You are not authorized to do that."))}
    end
  end

  defp save_form(socket, :edit, form_params) do
    case Forms.update_form(socket.assigns.current_scope, socket.assigns.form, form_params) do
      {:ok, form} ->
        {:noreply,
         socket
         |> put_flash(:info, gettext("Form updated successfully"))
         |> push_navigate(to: return_path(form))}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign_form(socket, changeset)}

      {:error, :unauthorized} ->
        {:noreply, put_flash(socket, :error, gettext("You are not authorized to do that."))}
    end
  end

  defp assign_form(socket, %Ecto.Changeset{} = changeset) do
    socket
    |> assign(:client_form, to_form(changeset))
    |> assign(:question_count, length(Ecto.Changeset.get_assoc(changeset, :questions)))
  end

  defp checked?(form_field),
    do: Phoenix.HTML.Form.normalize_value("checkbox", form_field.value)

  defp select?(form_field) do
    form_field.value == "select" || form_field.value == "multi_select" ||
      form_field.value == :select || form_field.value == :multi_select
  end

  defp return_path(form), do: ~p"/admin/events/#{form.event_id}/forms"
end
