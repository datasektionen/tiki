defmodule TikiWeb.FieldLabels do
  @moduledoc """
  The labels and descriptions of the fields that admins fill in, by schema
  and field. The edit forms and the event import preview both use these, so
  a field reads the same everywhere.

  Each field is `label` or `{label, description}`. Fields not listed for a
  schema fall back to `@shared`, then to the humanized field name. Each
  entry compiles to its own `label/2` (and `description/2`) clause with a
  literal `gettext` call, so `mix gettext.extract` finds every string.
  """
  use Gettext, backend: TikiWeb.Gettext

  alias Tiki.Events.Event
  alias Tiki.Forms.Question
  alias Tiki.PromoCodes.PromoCode
  alias Tiki.Releases.Release
  alias Tiki.Tickets.TicketBatch
  alias Tiki.Tickets.TicketType

  @stockholm "In 'Europe/Stockholm' timezone"
  @time_slot "For events with multiple time slots or days. In 'Europe/Stockholm' timezone"

  @fields %{
    Event => [
      start_time: {"Event start time", @stockholm},
      end_time: {"Event end time", @stockholm},
      location: "Location",
      image_url: "Event cover image",
      is_hidden: {"Hidden event", "The event will only be accessible using a direct link"},
      max_order_size: {"Max tickets per order", "Leave blank for unlimited"},
      default_form: "Default signup form"
    ],
    TicketBatch => [
      max_size: "Number of tickets",
      parent_batch: "Parent batch"
    ],
    TicketType => [
      start_time: {"Start time", @time_slot},
      end_time: {"End time", @time_slot},
      form: "Signup form",
      purchasable: {"Purchasable", "Uncheck to hide the ticket type from the checkout"},
      purchase_limit: {"Max number of tickets per order", "Leave blank for unlimited"},
      price: {"Price (kr)", "Set to 0 for free tickets"},
      release_time:
        {"Release time",
         "When the ticket type goes on sale. In 'Europe/Stockholm' timezone. Leave blank to sell immediately"},
      expire_time:
        {"Purchase deadline",
         "When sales of the ticket type close. In 'Europe/Stockholm' timezone. Leave blank for none"},
      ticket_batch: "Ticket batch",
      restricted:
        {"Requires promo code",
         "Hidden for buyers without a valid promo code for the ticket type."},
      promo_codes: "Promo codes"
    ],
    Release => [
      opens_at: {"Open time", "Time when release signup opens. In 'Europe/Stockholm' timezone."},
      signup_window_minutes:
        {"Signup window (minutes)", "Time users have to signup before tickets are allocated."},
      purchase_window_minutes:
        {"Purchase window (minutes)", "Time users have to purchase allocated tickets."},
      max_tickets_per_order: "Max tickets per order",
      ticket_batch: "Ticket batch"
    ],
    Question => [
      type: "Question Type",
      name: "Question",
      required: "Required",
      allow_other: "Allow \"Other\"",
      sensitive: "Contains sensitive information",
      purpose: "Purpose of collecting this information"
    ],
    PromoCode => [
      code: "Code",
      name: {"Name", "Optional, only shown to admins."}
    ]
  }

  @shared [name: "Name", description: "Description"]

  @doc "The label of `field` of `schema`."
  def label(schema, field)

  for {schema, fields} <- @fields, {field, entry} <- fields do
    label = with {label, _description} <- entry, do: label
    def label(unquote(schema), unquote(field)), do: gettext(unquote(label))
  end

  for {field, label} <- @shared do
    def label(_schema, unquote(field)), do: gettext(unquote(label))
  end

  def label(_schema, field), do: Phoenix.Naming.humanize(field)

  @doc "The description (help text) of `field` of `schema`, or nil."
  def description(schema, field)

  for {schema, fields} <- @fields, {field, {_label, description}} <- fields do
    def description(unquote(schema), unquote(field)), do: gettext(unquote(description))
  end

  def description(_schema, _field), do: nil

  @doc "The options of a select field of `schema`, as `[{label, value}]`."
  def options(Question, :type) do
    [
      {gettext("Text"), :text},
      {gettext("Long text"), :text_area},
      {gettext("Select"), :select},
      {gettext("Multiple select"), :multi_select},
      {gettext("Checkbox"), :checkbox},
      {gettext("Email"), :email}
    ]
  end

  @doc "The label of `value` among the options of `field` of `schema`."
  def option_label(schema, field, value) do
    value = to_string(value)
    Enum.find_value(options(schema, field), value, fn {l, v} -> to_string(v) == value && l end)
  end
end
