defmodule Tiki.EventSpecs.PromoCodesTest do
  use ExUnit.Case, async: true

  alias Tiki.EventSpecs.PromoCodes

  defp spec(promo_codes), do: %{"promo_codes" => promo_codes}

  test "generates a unique code for promo codes without one" do
    spec = PromoCodes.resolve(spec(%{"a" => %{"name" => "A"}, "b" => %{"code" => nil}}))

    assert %{"a" => %{"code" => a, "name" => "A"}, "b" => %{"code" => b}} = spec["promo_codes"]
    assert a =~ ~r/^[A-Z2-9]{6}$/
    assert a != b
  end

  test "literal codes are kept, and resolving twice changes nothing" do
    spec =
      PromoCodes.resolve(spec(%{"a" => %{"code" => "LITERAL", "name" => "A"}, "b" => %{}}))

    assert %{"a" => %{"code" => "LITERAL", "name" => "A"}} = spec["promo_codes"]
    assert PromoCodes.resolve(spec) == spec
  end

  test "leaves malformed data for decode to report" do
    assert PromoCodes.resolve(%{"promo_codes" => "nope"}) == %{"promo_codes" => "nope"}
    assert PromoCodes.resolve(spec(%{"a" => "nope"})) == spec(%{"a" => "nope"})
    assert PromoCodes.resolve(%{}) == %{}
    assert PromoCodes.resolve("nope") == "nope"
  end
end
