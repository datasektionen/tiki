defmodule Tiki.PromoCodesFixtures do
  @moduledoc """
  Test helpers for creating promo codes via the `Tiki.PromoCodes` context.
  """

  @doc """
  Generate a promo code for `event_id` that unlocks `ticket_types`.
  """
  def promo_code_fixture(event_id, ticket_types \\ [], attrs \\ %{}) do
    user = Tiki.AccountsFixtures.admin_user_fixture()
    scope = Tiki.Accounts.Scope.for(event: event_id, user: user.id)

    {:ok, promo_code} =
      attrs
      |> Enum.into(%{
        "code" => Tiki.PromoCodes.generate_code(),
        "name" => "Group 1",
        "ticket_type_ids" => Enum.map(ticket_types, & &1.id)
      })
      |> then(&Tiki.PromoCodes.create_promo_code(scope, &1))

    promo_code
  end
end
