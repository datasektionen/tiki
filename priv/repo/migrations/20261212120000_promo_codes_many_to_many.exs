defmodule Tiki.Repo.Migrations.PromoCodesManyToMany do
  use Ecto.Migration

  def up do
    create table(:promo_codes) do
      add :event_id, references(:events, on_delete: :delete_all, type: :binary_id), null: false
      add :code, :string, null: false
      add :name, :string

      timestamps(type: :naive_datetime_usec)
    end

    create unique_index(:promo_codes, [:event_id, "lower(code)"],
             name: :promo_codes_event_id_lower_code_index
           )

    create table(:promo_code_ticket_types, primary_key: false) do
      add :promo_code_id, references(:promo_codes, on_delete: :delete_all), null: false

      add :ticket_type_id, references(:ticket_types, on_delete: :delete_all, type: :binary_id),
        null: false
    end

    create unique_index(:promo_code_ticket_types, [:promo_code_id, :ticket_type_id])
    create index(:promo_code_ticket_types, [:ticket_type_id])

    alter table(:ticket_types) do
      add :restricted, :boolean, null: false, default: false
    end

    flush()

    # One promo code per distinct (event, code). Codes that differ only in case
    # collapse into one, since codes are now case-insensitive.
    execute """
    INSERT INTO promo_codes (event_id, code, inserted_at, updated_at)
    SELECT DISTINCT ON (tb.event_id, lower(trim(tt.promo_code)))
           tb.event_id, trim(tt.promo_code), now(), now()
    FROM ticket_types tt
    JOIN ticket_batches tb ON tb.id = tt.ticket_batch_id
    WHERE tt.promo_code IS NOT NULL AND trim(tt.promo_code) <> ''
    ORDER BY tb.event_id, lower(trim(tt.promo_code)), tt.promo_code
    """

    execute """
    INSERT INTO promo_code_ticket_types (promo_code_id, ticket_type_id)
    SELECT pc.id, tt.id
    FROM ticket_types tt
    JOIN ticket_batches tb ON tb.id = tt.ticket_batch_id
    JOIN promo_codes pc
      ON pc.event_id = tb.event_id AND lower(pc.code) = lower(trim(tt.promo_code))
    """

    execute """
    UPDATE ticket_types SET restricted = true
    WHERE promo_code IS NOT NULL AND trim(promo_code) <> ''
    """

    alter table(:ticket_types) do
      remove :promo_code
    end
  end

  def down do
    alter table(:ticket_types) do
      add :promo_code, :string
    end

    flush()

    # A ticket type may be linked to several codes; keep the first one.
    execute """
    UPDATE ticket_types tt SET promo_code = sub.code
    FROM (
      SELECT DISTINCT ON (pctt.ticket_type_id) pctt.ticket_type_id, pc.code
      FROM promo_code_ticket_types pctt
      JOIN promo_codes pc ON pc.id = pctt.promo_code_id
      ORDER BY pctt.ticket_type_id, pc.id
    ) sub
    WHERE tt.id = sub.ticket_type_id AND tt.restricted
    """

    alter table(:ticket_types) do
      remove :restricted
    end

    drop table(:promo_code_ticket_types)
    drop table(:promo_codes)
  end
end
