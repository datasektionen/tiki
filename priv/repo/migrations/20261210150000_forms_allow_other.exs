defmodule Tiki.Repo.Migrations.FormsAllowOther do
  use Ecto.Migration

  def change do
    alter table(:form_questions) do
      add :allow_other, :boolean, null: false, default: false
    end
  end
end
