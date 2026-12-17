defmodule TikiWeb.PurchaseLive.TicketsComponentTest do
  @moduledoc """
  Tests for the ticket selection on the event page (`TicketsComponent`).

  These go through the whole event page, like a buyer would, and only rely on
  the stable DOM ids of the component (`#ticket-type-<id>`, `-inc`, `-dec`,
  `-count`, `-status`, `#request-tickets`, `#tickets-error`,
  `#promo-code-form`, `#promo-code-error`), not on its markup.
  """
  use TikiWeb.ConnCase

  import Phoenix.LiveViewTest
  import Tiki.AccountsFixtures
  import Tiki.EventsFixtures
  import Tiki.PromoCodesFixtures
  import Tiki.TicketsFixtures

  alias Tiki.Accounts.Scope
  alias Tiki.Orders.Order
  alias Tiki.Repo

  setup %{conn: conn} do
    event = event_fixture(%{image_url: nil})
    batch = ticket_batch_fixture(%{event: event, max_size: 10})

    %{
      conn: log_in_user(conn, user_fixture()),
      event: event,
      batch: batch,
      public: ticket_type_fixture(%{ticket_batch_id: batch.id, price: 100})
    }
  end

  # -- helpers ---------------------------------------------------------------

  defp open(conn, event, params \\ %{}) do
    {:ok, view, _html} = live(conn, ~p"/events/#{event}?#{params}")
    view
  end

  defp other_buyer, do: log_in_user(build_conn(), user_fixture())

  defp inc(view, tt), do: view |> element("#ticket-type-#{tt.id}-inc") |> render_click()
  defp dec(view, tt), do: view |> element("#ticket-type-#{tt.id}-dec") |> render_click()

  defp select(view, tt, n), do: for(_ <- 1..n//1, do: inc(view, tt))

  defp count(view, tt) do
    view
    |> element("#ticket-type-#{tt.id}-count")
    |> render()
    |> LazyHTML.from_fragment()
    |> LazyHTML.text()
    |> String.trim()
    |> String.to_integer()
  end

  defp shown?(view, tt), do: has_element?(view, "#ticket-type-#{tt.id}")
  defp can_inc?(view, tt), do: has_element?(view, "#ticket-type-#{tt.id}-inc:not([disabled])")

  defp enter_code(view, code),
    do: view |> element("#promo-code-form") |> render_submit(%{"code" => code})

  defp buy(view), do: view |> element("#request-tickets") |> render_click()

  # Broadcasts reach the page as a PubSub message, which the page forwards to
  # the component with send_update (a second message). Rendering twice makes
  # sure both have been handled.
  defp sync(view) do
    render(view)
    render(view)
  end

  defp order_count, do: Repo.aggregate(Order, :count)

  defp buy_directly(event, tt, n, codes \\ []) do
    scope = Scope.for_user(user_fixture())
    {:ok, {:order, order}} = Tiki.Tickets.request_tickets(scope, event.id, %{tt.id => n}, codes)
    order
  end

  defp admin_scope(event), do: Scope.for(event: event.id, user: admin_user_fixture().id)

  # -- selecting tickets -----------------------------------------------------

  describe "selecting tickets" do
    test "plus and minus update the count", ctx do
      view = open(ctx.conn, ctx.event)

      assert count(view, ctx.public) == 0
      refute has_element?(view, "#ticket-type-#{ctx.public.id}-dec")
      refute has_element?(view, "#request-tickets")

      select(view, ctx.public, 3)
      assert count(view, ctx.public) == 3
      assert has_element?(view, "#request-tickets")

      dec(view, ctx.public)
      assert count(view, ctx.public) == 2

      dec(view, ctx.public)
      dec(view, ctx.public)
      assert count(view, ctx.public) == 0
      refute has_element?(view, "#ticket-type-#{ctx.public.id}-dec")
      refute has_element?(view, "#request-tickets")
    end

    test "can't select more than the purchase limit", ctx do
      tt = ticket_type_fixture(%{ticket_batch_id: ctx.batch.id, purchase_limit: 2})
      view = open(ctx.conn, ctx.event)

      select(view, tt, 2)
      assert count(view, tt) == 2
      refute can_inc?(view, tt)
    end

    test "can't select more than the event's max order size, across ticket types", ctx do
      Tiki.Repo.update!(Ecto.Changeset.change(ctx.event, max_order_size: 3))

      other = ticket_type_fixture(%{ticket_batch_id: ctx.batch.id})
      view = open(ctx.conn, ctx.event)

      select(view, ctx.public, 2)
      inc(view, other)

      refute can_inc?(view, ctx.public)
      refute can_inc?(view, other)
    end

    test "can't select more than are left", ctx do
      batch = ticket_batch_fixture(%{event: ctx.event, max_size: 2})
      tt = ticket_type_fixture(%{ticket_batch_id: batch.id})
      view = open(ctx.conn, ctx.event)

      select(view, tt, 2)
      assert count(view, tt) == 2
      refute can_inc?(view, tt)
    end

    test "sold out ticket types can't be selected", ctx do
      batch = ticket_batch_fixture(%{event: ctx.event, max_size: 1})
      tt = ticket_type_fixture(%{ticket_batch_id: batch.id})
      buy_directly(ctx.event, tt, 1)

      view = open(ctx.conn, ctx.event)

      assert shown?(view, tt)
      refute can_inc?(view, tt)
      assert has_element?(view, "#ticket-type-#{tt.id}-status", "Sold out")
    end

    test "non-purchasable ticket types are shown without controls", ctx do
      tt = ticket_type_fixture(%{ticket_batch_id: ctx.batch.id, purchasable: false})
      view = open(ctx.conn, ctx.event)

      assert shown?(view, tt)
      refute has_element?(view, "#ticket-type-#{tt.id}-inc")
      assert has_element?(view, "#ticket-type-#{tt.id}-status")
    end
  end

  # -- buying ----------------------------------------------------------------

  describe "buying" do
    test "reserves an order and goes to the purchase page", ctx do
      view = open(ctx.conn, ctx.event)
      select(view, ctx.public, 2)

      assert {:error, {:live_redirect, %{to: to}}} = buy(view)
      assert [order] = Repo.all(Order) |> Repo.preload(:tickets)
      assert to =~ ~p"/events/#{ctx.event}/purchase/#{order}"
      assert length(order.tickets) == 2
    end

    test "a hand-crafted event can't select or reserve a hidden ticket type", ctx do
      restricted = ticket_type_fixture(%{ticket_batch_id: ctx.batch.id, restricted: true})
      view = open(ctx.conn, ctx.event)

      target = with_target(view, "#tickets-component")
      render_click(target, "inc", %{"id" => restricted.id})
      render_click(target, "request-tickets", %{})

      assert has_element?(view, "#tickets-error")
      assert order_count() == 0
    end

    test "requesting a release ticket while signed out shows an error", ctx do
      batch = ticket_batch_fixture(%{event: ctx.event, max_size: 10})
      tt = ticket_type_fixture(%{ticket_batch_id: batch.id})
      Tiki.ReleasesFixtures.persisted_release_in_phase(:open, %{ticket_batch: batch})

      view = open(build_conn(), ctx.event)
      inc(view, tt)
      buy(view)

      assert has_element?(view, "#tickets-error")
      assert order_count() == 0
    end
  end

  # -- promo codes -----------------------------------------------------------

  describe "promo codes" do
    setup ctx do
      restricted = ticket_type_fixture(%{ticket_batch_id: ctx.batch.id, restricted: true})
      promo_code = promo_code_fixture(ctx.event.id, [restricted], %{"code" => "Group1"})
      %{restricted: restricted, promo_code: promo_code}
    end

    test "restricted ticket types are hidden until a valid code is entered", ctx do
      view = open(ctx.conn, ctx.event)

      assert shown?(view, ctx.public)
      refute shown?(view, ctx.restricted)

      enter_code(view, " group1 ")
      refute has_element?(view, "#promo-code-error")
      assert shown?(view, ctx.restricted)
    end

    test "an invalid code shows an error, clears the input and unlocks nothing", ctx do
      view = open(ctx.conn, ctx.event)

      enter_code(view, "wrong")
      assert has_element?(view, "#promo-code-error")
      assert has_element?(view, ~s(#promo-code-form input[name="code"][value=""]))
      refute shown?(view, ctx.restricted)

      view |> element("#promo-code-form") |> render_change(%{"code" => "G"})
      refute has_element?(view, "#promo-code-error")
    end

    test "a code in the URL unlocks ticket types", ctx do
      view = open(ctx.conn, ctx.event, %{"promo_codes" => ["GROUP1"]})
      assert shown?(view, ctx.restricted)
    end

    test "a code from another event unlocks nothing", ctx do
      other_event = ticket_batch_fixture().event_id
      promo_code_fixture(other_event, [], %{"code" => "ELSEWHERE"})

      view = open(ctx.conn, ctx.event)
      enter_code(view, "ELSEWHERE")

      assert has_element?(view, "#promo-code-error")
      refute shown?(view, ctx.restricted)
    end

    test "entering a code keeps the current selection", ctx do
      view = open(ctx.conn, ctx.event)
      select(view, ctx.public, 2)

      enter_code(view, "Group1")

      assert count(view, ctx.public) == 2
      assert count(view, ctx.restricted) == 0
    end

    test "buying an unlocked ticket type works and keeps the code in the URL", ctx do
      view = open(ctx.conn, ctx.event)
      enter_code(view, "group1")
      inc(view, ctx.restricted)

      assert {:error, {:live_redirect, %{to: to}}} = buy(view)
      assert order_count() == 1
      assert to =~ "promo_codes"
      assert to =~ "group1"
    end
  end

  # -- several buyers at once ------------------------------------------------

  describe "live updates from other buyers" do
    test "when someone else buys the last tickets, the page shows sold out", ctx do
      batch = ticket_batch_fixture(%{event: ctx.event, max_size: 2})
      tt = ticket_type_fixture(%{ticket_batch_id: batch.id})

      viewer = open(ctx.conn, ctx.event)
      assert can_inc?(viewer, tt)

      buyer = open(other_buyer(), ctx.event)
      select(buyer, tt, 2)
      buy(buyer)

      sync(viewer)
      refute can_inc?(viewer, tt)
      assert has_element?(viewer, "#ticket-type-#{tt.id}-status", "Sold out")
    end

    test "a selection is reduced to what is left after someone else buys", ctx do
      batch = ticket_batch_fixture(%{event: ctx.event, max_size: 3})
      tt = ticket_type_fixture(%{ticket_batch_id: batch.id})

      viewer = open(ctx.conn, ctx.event)
      select(viewer, tt, 2)

      buy_directly(ctx.event, tt, 2)
      sync(viewer)

      assert count(viewer, tt) == 1
      refute can_inc?(viewer, tt)
    end

    test "selections on other ticket types are kept when someone else buys", ctx do
      batch = ticket_batch_fixture(%{event: ctx.event, max_size: 2})
      scarce = ticket_type_fixture(%{ticket_batch_id: batch.id})

      viewer = open(ctx.conn, ctx.event)
      select(viewer, ctx.public, 3)

      buy_directly(ctx.event, scarce, 2)
      sync(viewer)

      assert count(viewer, ctx.public) == 3
      refute can_inc?(viewer, scarce)
    end

    test "tickets become available again when someone else's order is cancelled", ctx do
      batch = ticket_batch_fixture(%{event: ctx.event, max_size: 1})
      tt = ticket_type_fixture(%{ticket_batch_id: batch.id})
      order = buy_directly(ctx.event, tt, 1)

      viewer = open(ctx.conn, ctx.event)
      refute can_inc?(viewer, tt)

      {:ok, _} = Tiki.Orders.maybe_cancel_order(order.id)
      sync(viewer)

      assert can_inc?(viewer, tt)
      refute has_element?(viewer, "#ticket-type-#{tt.id}-status")
    end

    test "two buyers racing for the last ticket: only one gets it", ctx do
      batch = ticket_batch_fixture(%{event: ctx.event, max_size: 1})
      tt = ticket_type_fixture(%{ticket_batch_id: batch.id})

      first = open(ctx.conn, ctx.event)
      second = open(other_buyer(), ctx.event)
      inc(first, tt)
      inc(second, tt)

      assert {:error, {:live_redirect, _}} = buy(first)

      # The second buyer's click can be handled before or after the sold-out
      # update reaches their page. Either way they get an error, not an order.
      if has_element?(second, "#request-tickets"), do: buy(second)

      sync(second)
      assert order_count() == 1
      assert count(second, tt) == 0
      refute can_inc?(second, tt)
    end

    test "an unlocked promo code and its selection survive updates", ctx do
      batch = ticket_batch_fixture(%{event: ctx.event, max_size: 5})
      restricted = ticket_type_fixture(%{ticket_batch_id: batch.id, restricted: true})
      promo_code_fixture(ctx.event.id, [restricted], %{"code" => "Group1"})

      viewer = open(ctx.conn, ctx.event)
      enter_code(viewer, "group1")
      select(viewer, restricted, 2)
      select(viewer, ctx.public, 1)

      # Someone else uses the same code to buy from the same batch.
      buy_directly(ctx.event, restricted, 2, ["GROUP1"])
      sync(viewer)

      assert shown?(viewer, restricted)
      assert count(viewer, restricted) == 2
      assert count(viewer, ctx.public) == 1
      assert can_inc?(viewer, restricted)

      # And buying still works with the code entered before the update.
      assert {:error, {:live_redirect, _}} = buy(viewer)
      assert order_count() == 2
    end

    test "other viewers don't see ticket types someone else unlocked", ctx do
      restricted = ticket_type_fixture(%{ticket_batch_id: ctx.batch.id, restricted: true})
      promo_code_fixture(ctx.event.id, [restricted], %{"code" => "Group1"})

      with_code = open(ctx.conn, ctx.event)
      without_code = open(other_buyer(), ctx.event)

      enter_code(with_code, "Group1")
      inc(with_code, restricted)
      buy(with_code)

      sync(without_code)
      refute shown?(without_code, restricted)
    end
  end

  describe "live updates from admins" do
    test "a ticket type made restricted disappears for viewers without a code", ctx do
      viewer = open(ctx.conn, ctx.event)
      select(viewer, ctx.public, 2)

      {:ok, _} =
        Tiki.Tickets.update_ticket_type(admin_scope(ctx.event), ctx.public, %{restricted: true})

      sync(viewer)
      refute shown?(viewer, ctx.public)

      # The dropped selection can't be bought either.
      refute has_element?(viewer, "#request-tickets")
    end

    test "a ticket type made unavailable loses its controls, other selections stay", ctx do
      other = ticket_type_fixture(%{ticket_batch_id: ctx.batch.id})

      viewer = open(ctx.conn, ctx.event)
      select(viewer, other, 1)

      {:ok, _} =
        Tiki.Tickets.update_ticket_type(admin_scope(ctx.event), ctx.public, %{
          purchasable: false
        })

      sync(viewer)
      assert shown?(viewer, ctx.public)
      refute has_element?(viewer, "#ticket-type-#{ctx.public.id}-inc")
      assert count(viewer, other) == 1
    end

    test "a new ticket type shows up without reloading", ctx do
      viewer = open(ctx.conn, ctx.event)

      new_tt = ticket_type_fixture(%{ticket_batch_id: ctx.batch.id})
      sync(viewer)

      assert shown?(viewer, new_tt)
      assert can_inc?(viewer, new_tt)
    end
  end
end
