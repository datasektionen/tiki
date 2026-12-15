defmodule Tiki.PromoCodes.PromoCode do
  use Tiki.Schema
  use Gettext, backend: TikiWeb.Gettext
  import Ecto.Changeset

  @derive {Tiki.EventSpec,
           fields: [:code, :name],
           skip: [:event, :ticket_types],
           optional: [:code],
           docs: [
             code:
               "The code buyers enter, case-insensitive. If left out, a code is generated on import."
           ]}
  schema "promo_codes" do
    field :code, :string
    field :name, :string

    belongs_to :event, Tiki.Events.Event, type: :binary_id

    many_to_many :ticket_types, Tiki.Tickets.TicketType,
      join_through: "promo_code_ticket_types",
      on_replace: :delete

    timestamps()
  end

  @doc false
  def changeset(promo_code, attrs) do
    promo_code
    |> cast(attrs, [:code, :name], empty_values: [""])
    |> update_change(:code, &String.trim/1)
    |> validate_required([:code])
    |> validate_length(:code, min: 3, max: 64)
    |> unique_constraint(:code,
      name: :promo_codes_event_id_lower_code_index,
      message: gettext("already exists for this event")
    )
  end
end
