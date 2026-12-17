defmodule TikiWeb.Component.Badge do
  @moduledoc false
  use TikiWeb.Component

  @doc """
  Renders a badge. It is a `<span>`, so it can be used inside buttons and text.

  ## Examples

      <.badge>Badge</.badge>
      <.badge variant="destructive">Badge</.badge>
  """
  attr :class, :string, default: nil

  attr :variant, :string,
    values: ~w(default secondary destructive outline success warning),
    default: "default",
    doc: "the badge variant style"

  attr :rest, :global
  slot :inner_block, required: true

  def badge(assigns) do
    assigns = assign(assigns, :variant_class, variant(assigns))

    ~H"""
    <span
      class={
        classes([
          "inline-flex items-center rounded-full border px-2.5 py-0.5 text-xs font-semibold transition-colors focus:ring-2 focus:ring-ring focus:ring-offset-2 focus:outline-hidden",
          @variant_class,
          @class
        ])
      }
      {@rest}
    >
      {render_slot(@inner_block)}
    </span>
    """
  end

  @variants %{
    variant: %{
      "default" => "border-transparent bg-primary text-primary-foreground hover:bg-primary/80",
      "success" => "border-transparent bg-success-background text-success",
      "secondary" =>
        "border-transparent bg-secondary text-secondary-foreground hover:bg-secondary/80",
      "destructive" =>
        "border-transparent bg-destructive text-destructive-foreground hover:bg-destructive/80",
      "warning" =>
        "border-transparent bg-warning-background text-warning-foreground hover:text-warning-foreground/80",
      "outline" => "text-foreground"
    }
  }

  @default_variants %{
    variant: "default"
  }

  defp variant(props) do
    variants = Map.merge(@default_variants, props)

    Enum.map_join(variants, " ", fn {key, value} -> @variants[key][value] end)
  end
end
