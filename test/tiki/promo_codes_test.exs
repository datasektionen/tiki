defmodule Tiki.PromoCodesTest do
  use Tiki.DataCase

  import Tiki.AccountsFixtures
  import Tiki.PromoCodesFixtures
  import Tiki.TicketsFixtures

  alias Tiki.Accounts.Scope
  alias Tiki.PromoCodes
  alias Tiki.PromoCodes.PromoCode
  alias Tiki.Tickets

  defp setup_event(_) do
    batch = ticket_batch_fixture(%{max_size: 10})
    public = ticket_type_fixture(%{ticket_batch_id: batch.id})
    restricted = ticket_type_fixture(%{ticket_batch_id: batch.id, restricted: true})
    restricted2 = ticket_type_fixture(%{ticket_batch_id: batch.id, restricted: true})

    %{
      event_id: batch.event_id,
      public: public,
      restricted: restricted,
      restricted2: restricted2,
      admin_scope: Scope.for(event: batch.event_id, user: admin_user_fixture().id)
    }
  end

  describe "promo code management" do
    setup :setup_event

    test "create_promo_code/2 links several ticket types", ctx do
      assert {:ok, %PromoCode{} = pc} =
               PromoCodes.create_promo_code(ctx.admin_scope, %{
                 "code" => "  Group1 ",
                 "name" => "Group 1",
                 "ticket_type_ids" => [ctx.restricted.id, ctx.restricted2.id]
               })

      assert pc.code == "Group1"
      assert pc.name == "Group 1"

      assert pc.ticket_types |> Enum.map(& &1.id) |> Enum.sort() ==
               Enum.sort([ctx.restricted.id, ctx.restricted2.id])
    end

    test "a ticket type can be unlocked by several codes", ctx do
      a = promo_code_fixture(ctx.event_id, [ctx.restricted])
      b = promo_code_fixture(ctx.event_id, [ctx.restricted])

      for code <- [a.code, b.code] do
        assert PromoCodes.unlocked_ticket_type_ids(ctx.event_id, [code]) ==
                 MapSet.new([ctx.restricted.id])
      end
    end

    test "codes are unique per event, case-insensitively", ctx do
      promo_code_fixture(ctx.event_id, [], %{"code" => "SAME"})

      assert {:error, changeset} =
               PromoCodes.create_promo_code(ctx.admin_scope, %{"code" => "same"})

      assert %{code: [_]} = errors_on(changeset)

      other = ticket_batch_fixture()
      assert promo_code_fixture(other.event_id, [], %{"code" => "same"})
    end

    test "rejects ticket types from another event", ctx do
      other_tt = ticket_type_fixture()

      assert {:error, changeset} =
               PromoCodes.create_promo_code(ctx.admin_scope, %{
                 "code" => "ABCDEF",
                 "ticket_type_ids" => [ctx.restricted.id, other_tt.id]
               })

      assert %{ticket_types: [_]} = errors_on(changeset)

      assert {:error, _} =
               PromoCodes.create_promo_code(ctx.admin_scope, %{
                 "code" => "ABCDEF",
                 "ticket_type_ids" => ["not-a-uuid"]
               })
    end

    test "update_promo_code/3 replaces links, delete_promo_code/2 removes it", ctx do
      pc = promo_code_fixture(ctx.event_id, [ctx.restricted])

      assert {:ok, pc} =
               PromoCodes.update_promo_code(ctx.admin_scope, pc, %{
                 "ticket_type_ids" => [ctx.restricted2.id]
               })

      assert Enum.map(pc.ticket_types, & &1.id) == [ctx.restricted2.id]

      assert {:ok, _} = PromoCodes.delete_promo_code(ctx.admin_scope, pc)
      assert PromoCodes.list_promo_codes(ctx.event_id) == []
    end

    test "requires event_manage", ctx do
      scope = Scope.for(event: ctx.event_id, user: user_fixture().id)
      pc = promo_code_fixture(ctx.event_id)

      assert {:error, :unauthorized} = PromoCodes.create_promo_code(scope, %{"code" => "ABCDEF"})
      assert {:error, :unauthorized} = PromoCodes.update_promo_code(scope, pc, %{"code" => "X"})
      assert {:error, :unauthorized} = PromoCodes.delete_promo_code(scope, pc)
    end

    test "valid_code?/2 is case-insensitive and scoped to the event", ctx do
      pc = promo_code_fixture(ctx.event_id, [], %{"code" => "Hello"})

      assert PromoCodes.valid_code?(ctx.event_id, " hELLo ")
      refute PromoCodes.valid_code?(ctx.event_id, "nope")
      refute PromoCodes.valid_code?(ticket_batch_fixture().event_id, pc.code)
    end

    test "generate_code/0 uses the readable alphabet" do
      for _ <- 1..50 do
        assert PromoCodes.generate_code() =~ ~r/^[ABCDEFGHJKMNPQRSTUVWXYZ2-9]{6}$/
      end
    end
  end

  describe "Tickets.request_tickets/4 with restricted ticket types" do
    setup :setup_event

    test "public ticket types need no code", ctx do
      scope = Scope.for_user(user_fixture())

      assert {:ok, {:order, _}} =
               Tickets.request_tickets(scope, ctx.event_id, %{ctx.public.id => 1})
    end

    test "restricted ticket type without a code is rejected", ctx do
      scope = Scope.for_user(user_fixture())

      assert {:error, :unknown_ticket_type} =
               Tickets.request_tickets(scope, ctx.event_id, %{ctx.restricted.id => 1})

      assert {:error, :unknown_ticket_type} =
               Tickets.request_tickets(scope, ctx.event_id, %{ctx.restricted.id => 1}, ["wrong"])
    end

    test "restricted ticket type with a matching code is reserved (any case)", ctx do
      pc = promo_code_fixture(ctx.event_id, [ctx.restricted], %{"code" => "Group1"})
      scope = Scope.for_user(user_fixture())

      assert pc.code == "Group1"

      assert {:ok, {:order, _}} =
               Tickets.request_tickets(scope, ctx.event_id, %{ctx.restricted.id => 1}, ["group1"])
    end

    test "a code only unlocks its own ticket types", ctx do
      pc = promo_code_fixture(ctx.event_id, [ctx.restricted])
      scope = Scope.for_user(user_fixture())

      assert {:error, :unknown_ticket_type} =
               Tickets.request_tickets(
                 scope,
                 ctx.event_id,
                 %{ctx.restricted.id => 1, ctx.restricted2.id => 1},
                 [pc.code]
               )
    end

    test "ticket types of another event are rejected", ctx do
      other = ticket_type_fixture()
      scope = Scope.for_user(user_fixture())

      assert {:error, :unknown_ticket_type} =
               Tickets.request_tickets(scope, ctx.event_id, %{other.id => 1})
    end

    test "applies to release signups too", _ctx do
      batch = ticket_batch_fixture(%{max_size: 10})
      tt = ticket_type_fixture(%{ticket_batch_id: batch.id, restricted: true})
      _release = Tiki.ReleasesFixtures.persisted_release_in_phase(:open, %{ticket_batch: batch})
      pc = promo_code_fixture(batch.event_id, [tt])
      scope = Scope.for_user(user_fixture())

      assert {:error, :unknown_ticket_type} =
               Tickets.request_tickets(scope, batch.event_id, %{tt.id => 1})

      assert {:ok, {:signup, _}} =
               Tickets.request_tickets(scope, batch.event_id, %{tt.id => 1}, [pc.code])
    end
  end
end
