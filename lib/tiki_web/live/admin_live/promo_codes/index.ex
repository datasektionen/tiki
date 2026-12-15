defmodule TikiWeb.AdminLive.PromoCodes.Index do
  use TikiWeb, :live_view

  alias Tiki.Events
  alias Tiki.Localizer
  alias Tiki.PromoCodes
  alias Tiki.PromoCodes.PromoCode
  alias TikiWeb.FieldLabels

  import TikiWeb.Component.Sheet

  @impl Phoenix.LiveView
  def render(assigns) do
    ~H"""
    <.header>
      {gettext("Promo codes")}
      <:subtitle>
        {gettext(
          "Promo codes unlock ticket types that require a code. One code can unlock several ticket types."
        )}
      </:subtitle>
      <:actions>
        <.link navigate={~p"/admin/events/#{@event}/promo-codes/new"}>
          <.button id="new-promo-code">{gettext("New promo code")}</.button>
        </.link>
      </:actions>
    </.header>

    <.table id="promo-codes" rows={@streams.promo_codes}>
      <:col :let={{_id, pc}} label={FieldLabels.label(PromoCode, :code)}>
        <span class="font-mono text-xs">{pc.code}</span>
      </:col>
      <:col :let={{_id, pc}} label={gettext("Name")}>{pc.name}</:col>
      <:col :let={{_id, pc}} label={gettext("Unlocks")}>
        {pc.ticket_types |> Enum.map(&Localizer.localize(&1).name) |> Enum.join(", ")}
      </:col>
      <:action :let={{_id, pc}}>
        <.link navigate={~p"/admin/events/#{@event}/promo-codes/#{pc}/edit"}>
          {gettext("Edit")}
        </.link>
      </:action>
      <:action :let={{_id, pc}}>
        <.link
          id={"delete-promo-code-#{pc.id}"}
          phx-click={JS.push("delete", value: %{id: pc.id})}
          data-confirm={gettext("Are you sure?")}
        >
          {gettext("Delete")}
        </.link>
      </:action>
    </.table>

    <.sheet :if={@live_action in [:new, :edit]} class="">
      <.sheet_content
        show
        id="promo-code-sheet"
        side="right"
        class="w-full"
        on_cancel={JS.patch(~p"/admin/events/#{@event}/promo-codes")}
      >
        <.header>
          {@page_title}
        </.header>

        <.simple_form for={@form} id="promo-code-form" phx-change="validate" phx-submit="save">
          <.input field={@form[:code]} type="text" label={FieldLabels.label(PromoCode, :code)}>
            <:label_button>
              <.button
                type="button"
                id="generate-promo-code"
                variant="outline"
                phx-click="generate"
                class="h-7 gap-1 text-sm"
              >
                {gettext("Generate")}
              </.button>
            </:label_button>
          </.input>

          <.input
            field={@form[:name]}
            type="text"
            label={FieldLabels.label(PromoCode, :name)}
            description={FieldLabels.description(PromoCode, :name)}
          />

          <fieldset id="promo-code-ticket-types" class="flex flex-col gap-2">
            <legend class="mb-2 text-sm font-medium">{gettext("Unlocks ticket types")}</legend>
            <input type="hidden" name="promo_code[ticket_type_ids][]" value="" />
            <.batch_node :for={node <- @batch_tree} node={node} selected_ids={@selected_ids} />
            <.error :for={msg <- Enum.map(@form[:ticket_types].errors, &translate_error/1)}>
              {msg}
            </.error>
          </fieldset>

          <:actions>
            <.button phx-disable-with={gettext("Saving...")}>{gettext("Save promo code")}</.button>
          </:actions>
        </.simple_form>
      </.sheet_content>
    </.sheet>
    """
  end

  @impl Phoenix.LiveView
  def mount(%{"event_id" => event_id}, _session, socket) do
    event = Events.get_event!(event_id, preload_ticket_types: true)

    case Tiki.Policy.authorize(:event_view, socket.assigns.current_user, event) do
      :ok ->
        {:ok,
         socket
         |> assign(event: event, batch_tree: batch_tree(event.ticket_batches, nil))
         |> stream(:promo_codes, PromoCodes.list_promo_codes(event.id))
         |> assign_breadcrumbs([
           {"Dashboard", ~p"/admin"},
           {"Events", ~p"/admin/events"},
           {Localizer.localize(event).name, ~p"/admin/events/#{event}"},
           {"Promo codes", ~p"/admin/events/#{event}/promo-codes"}
         ])}

      {:error, :unauthorized} ->
        {:ok,
         socket
         |> put_flash(:error, gettext("You are not authorized to do that."))
         |> redirect(to: ~p"/admin")}
    end
  end

  @impl Phoenix.LiveView
  def handle_params(params, _url, socket) do
    {:noreply, apply_action(socket, socket.assigns.live_action, params)}
  end

  defp apply_action(socket, :index, _params) do
    assign(socket, page_title: gettext("Promo codes"), promo_code: nil)
  end

  defp apply_action(socket, :new, _params) do
    promo_code = %PromoCode{event_id: socket.assigns.event.id, ticket_types: []}

    socket
    |> assign(page_title: gettext("New promo code"), promo_code: promo_code)
    |> assign_form(%{"code" => PromoCodes.generate_code()})
  end

  defp apply_action(socket, :edit, %{"promo_code_id" => id}) do
    promo_code = PromoCodes.get_promo_code!(id)

    if promo_code.event_id == socket.assigns.event.id do
      socket
      |> assign(page_title: gettext("Edit promo code"), promo_code: promo_code)
      |> assign_form(%{})
    else
      socket
      |> put_flash(:error, gettext("You are not authorized to do that."))
      |> push_navigate(to: ~p"/admin/events/#{socket.assigns.event}/promo-codes")
    end
  end

  @impl Phoenix.LiveView
  def handle_event("validate", %{"promo_code" => params}, socket) do
    {:noreply, assign_form(socket, params, :validate)}
  end

  def handle_event("generate", _params, socket) do
    params = Map.put(socket.assigns.form.params, "code", PromoCodes.generate_code())
    {:noreply, assign_form(socket, params)}
  end

  def handle_event("save", %{"promo_code" => params}, socket) do
    %{current_scope: scope, promo_code: promo_code} = socket.assigns

    result =
      case socket.assigns.live_action do
        :new -> PromoCodes.create_promo_code(scope, params)
        :edit -> PromoCodes.update_promo_code(scope, promo_code, params)
      end

    case result do
      {:ok, promo_code} ->
        {:noreply,
         socket
         |> put_flash(:info, gettext("Promo code saved"))
         |> stream_insert(:promo_codes, promo_code)
         |> push_patch(to: ~p"/admin/events/#{socket.assigns.event}/promo-codes")}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply,
         assign(socket,
           form: to_form(changeset, action: :insert),
           selected_ids: Map.get(params, "ticket_type_ids", [])
         )}

      {:error, :unauthorized} ->
        {:noreply, put_flash(socket, :error, gettext("You are not authorized to do that."))}
    end
  end

  def handle_event("delete", %{"id" => id}, socket) do
    # delete_promo_code/2 authorizes against the code's own event.
    promo_code = PromoCodes.get_promo_code!(id)

    case PromoCodes.delete_promo_code(socket.assigns.current_scope, promo_code) do
      {:ok, _} ->
        {:noreply, stream_delete(socket, :promo_codes, promo_code)}

      {:error, :unauthorized} ->
        {:noreply, put_flash(socket, :error, gettext("You are not authorized to do that."))}
    end
  end

  attr :node, :map, required: true
  attr :selected_ids, :list, required: true

  # One batch with its ticket types, and its child batches nested below, like
  # the Tickets page.
  defp batch_node(assigns) do
    ~H"""
    <div id={"promo-code-batch-#{@node.batch.id}"} class="flex flex-col">
      <div class="text-muted-foreground inline-flex items-center gap-2 py-1 text-sm">
        <.icon name="hero-rectangle-stack" class="size-4" />
        {@node.batch.name}
      </div>
      <div class="border-border ml-2 flex flex-col border-l pl-4">
        <div
          :for={tt <- Enum.sort_by(@node.batch.ticket_types, &{&1.price, &1.name})}
          class="flex items-center gap-3 py-1.5 text-sm"
        >
          <label class="flex items-center gap-3">
            <input
              type="checkbox"
              id={"promo-code-tt-#{tt.id}"}
              name="promo_code[ticket_type_ids][]"
              value={tt.id}
              checked={tt.id in @selected_ids}
              class="border-primary text-primary bg-background size-4 rounded-sm shadow-sm checked:bg-primary focus:ring-0 dark:checked:bg-dark-checkmark dark:checked:text-primary"
            />
            <span>{Localizer.localize(tt).name}</span>
            <span class="text-muted-foreground">{tt.price} kr</span>
          </label>
          <%!-- Outside the label, so clicking the icon doesn't toggle the checkbox. --%>
          <.tooltip
            :if={!tt.restricted}
            id={"promo-code-tt-warning-trigger-#{tt.id}"}
            class="flex items-center"
          >
            <.icon name="hero-exclamation-triangle" class="text-chart-3 size-4" />
            <span class="sr-only">{gettext("Visible to everyone")}</span>
            <.tooltip_content
              id={"promo-code-tt-warning-#{tt.id}"}
              side="right"
              class="w-64 whitespace-normal"
            >
              {gettext(
                "This ticket type doesn't require a promo code, so everyone can already see it. Enable \"Requires promo code\" on the ticket type to hide it."
              )}
            </.tooltip_content>
          </.tooltip>
        </div>
        <.batch_node :for={child <- @node.children} node={child} selected_ids={@selected_ids} />
      </div>
    </div>
    """
  end

  defp batch_tree(batches, parent_id) do
    for batch <- Enum.sort_by(batches, & &1.name), batch.parent_batch_id == parent_id do
      %{batch: batch, children: batch_tree(batches, batch.id)}
    end
  end

  defp assign_form(socket, params, action \\ nil) do
    %{promo_code: promo_code} = socket.assigns
    changeset = PromoCodes.change_promo_code(promo_code, params)

    selected_ids =
      case params do
        %{"ticket_type_ids" => ids} when is_list(ids) -> ids
        _ -> Enum.map(promo_code.ticket_types, & &1.id)
      end

    socket
    |> assign(form: to_form(changeset, action: action), selected_ids: selected_ids)
  end
end
