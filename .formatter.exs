[
  import_deps: [:ecto, :ecto_sql, :phoenix, :let_me, :oban],
  subdirectories: ["priv/*/migrations", "docs"],
  plugins: [Phoenix.LiveView.HTMLFormatter],
  attribute_formatters: %{class: CanonicalTailwind},
  canonical_tailwind: [profile: :default],
  inputs: ["*.{heex,ex,exs}", "{config,lib,test,docs}/**/*.{heex,ex,exs}", "priv/*/seeds.exs"],
  locals_without_parens: [tab: 3]
]
