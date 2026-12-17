defmodule Tiki.Teams.Team do
  use Tiki.Schema
  import Ecto.Changeset

  schema "teams" do
    field :name, :string
    field :logo_url, :string
    field :description, :string
    field :contact_email, :string

    field :slug, :string
    field :membership_source, Ecto.Enum, values: [:local, :hive], default: :local

    has_many :members, Tiki.Teams.Membership

    timestamps()
  end

  @doc false
  def changeset(team, attrs) do
    team
    |> cast(attrs, [:name, :logo_url, :description, :contact_email])
    |> validate_required([:name, :contact_email])
  end

  @doc "Also casts the slug and where members come from: for site admins only."
  def admin_changeset(team, attrs) do
    team
    |> changeset(attrs)
    |> cast(attrs, [:slug, :membership_source])
    |> validate_format(:slug, ~r/^[a-z0-9]+(-[a-z0-9]+)*$/)
    |> unique_constraint(:slug)
    |> validate_hive_slug()
  end

  # A Hive team's members are found by its slug.
  defp validate_hive_slug(changeset) do
    if get_field(changeset, :membership_source) == :hive,
      do: validate_required(changeset, :slug),
      else: changeset
  end
end
