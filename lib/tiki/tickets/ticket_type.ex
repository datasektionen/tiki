defmodule Tiki.Tickets.TicketType do
  use Tiki.Schema
  import Ecto.Changeset

  @derive {Tiki.EventSpec,
           fields: [
             :name,
             :name_sv,
             :description,
             :description_sv,
             :price,
             :restricted,
             :release_time,
             :expire_time,
             :purchase_limit,
             :purchasable,
             :start_time,
             :end_time
           ],
           refs: [:form, :promo_codes],
           skip: [:ticket_batch, :tickets],
           docs: [
             restricted:
               "Hidden from buyers unless they enter one of the ticket type's promo codes.",
             promo_codes:
               "The keys of the promo codes in `promo_codes` that unlock this ticket type. " <>
                 "Only has an effect when `restricted` is true.",
             form: "The key of a form in `forms`. Defaults to the event's default form."
           ]}
  @primary_key {:id, Ecto.UUID, autogenerate: false}
  schema "ticket_types" do
    field :name, :string
    field :name_sv, :string
    field :description, :string
    field :description_sv, :string
    field :price, :integer
    field :restricted, :boolean, default: false

    # TODO: implement release time and expire time
    field :release_time, Tiki.Types.DatetimeStockholm
    field :expire_time, Tiki.Types.DatetimeStockholm

    # ticket limits in orders
    field :purchase_limit, :integer
    field :purchasable, :boolean, default: true

    # For events with different time slots for different ticket types, eg. spex showings on multiple days
    field :start_time, Tiki.Types.DatetimeStockholm
    field :end_time, Tiki.Types.DatetimeStockholm

    belongs_to :ticket_batch, Tiki.Tickets.TicketBatch
    belongs_to :form, Tiki.Forms.Form

    has_many :tickets, Tiki.Orders.Ticket

    many_to_many :promo_codes, Tiki.PromoCodes.PromoCode, join_through: "promo_code_ticket_types"

    timestamps()
  end

  @doc false
  def changeset(ticket_types, attrs) do
    ticket_types
    |> cast(attrs, [
      :name,
      :name_sv,
      :description,
      :description_sv,
      :purchasable,
      :price,
      :release_time,
      :expire_time,
      :ticket_batch_id,
      :restricted,
      :start_time,
      :end_time,
      :form_id,
      :purchase_limit
    ])
    |> validate_required([
      :name,
      :name_sv,
      :description,
      :description_sv,
      :purchasable,
      :price,
      :ticket_batch_id,
      :form_id
    ])
    |> validate_number(:price, greater_than_or_equal_to: 0)
  end
end

defimpl Tiki.Localization, for: Tiki.Tickets.TicketType do
  def localize(ticket_type, "sv") do
    %Tiki.Tickets.TicketType{
      ticket_type
      | name: ticket_type.name_sv,
        description: ticket_type.description_sv
    }
  end

  def localize(ticket_type, "en"), do: ticket_type
end
