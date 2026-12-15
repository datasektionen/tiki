defmodule Tiki.EventSpecs.PromoCodes do
  @moduledoc """
  Gives every promo code without a `code` a generated one, unique within the
  spec. Runs on raw data before decode (the reason `code` is `optional` in
  `Tiki.PromoCodes.PromoCode`'s derive), so the preview shows the codes the
  import will use.
  """

  def resolve(%{"promo_codes" => promo_codes} = spec) when is_map(promo_codes) do
    taken =
      for {_key, %{"code" => code}} <- promo_codes, is_binary(code), into: MapSet.new() do
        String.downcase(code)
      end

    # Sorted by key, so the same spec gets its codes in a stable order.
    {promo_codes, _taken} =
      promo_codes
      |> Enum.sort_by(&elem(&1, 0))
      |> Enum.map_reduce(taken, fn
        {key, %{} = promo_code}, taken ->
          case promo_code["code"] do
            nil ->
              code = unique_code(taken)
              {{key, Map.put(promo_code, "code", code)}, MapSet.put(taken, String.downcase(code))}

            _code ->
              {{key, promo_code}, taken}
          end

        other, taken ->
          {other, taken}
      end)

    %{spec | "promo_codes" => Map.new(promo_codes)}
  end

  # Anything else is left for decode to report.
  def resolve(spec), do: spec

  defp unique_code(taken) do
    code = Tiki.PromoCodes.generate_code()
    if String.downcase(code) in taken, do: unique_code(taken), else: code
  end
end
