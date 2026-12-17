defmodule Tiki.Repo.Migrations.TeamsHiveSource do
  use Ecto.Migration

  def change do
    alter table(:teams) do
      add :slug, :string
      add :membership_source, :string, null: false, default: "local"
    end

    create unique_index(:teams, [:slug])
  end
end
