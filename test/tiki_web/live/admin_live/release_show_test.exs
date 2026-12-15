defmodule TikiWeb.AdminLive.ReleaseShowTest do
  use TikiWeb.ConnCase

  import Phoenix.LiveViewTest
  import Tiki.ReleasesFixtures
  import Tiki.TicketsFixtures
  import Tiki.AccountsFixtures

  alias TikiWeb.FormsLiveHelpers

  setup :register_and_log_in_user

  setup %{conn: conn, user: user} do
    batch = ticket_batch_fixture(%{max_size: 10})
    tt = ticket_type_fixture(%{ticket_batch_id: batch.id, purchase_limit: 5})
    release = persisted_release_in_phase(:open, %{ticket_batch: batch, max_tickets_per_order: 5})
    event = Tiki.Events.get_event!(batch.event_id)

    {:ok, _} = FunWithFlags.enable(:releases, for_actor: event)

    %{
      event: event,
      release: release,
      tt: tt,
      conn: FormsLiveHelpers.as_team_admin(conn, user, event)
    }
  end

  test "signup stats update live when people sign up and cancel", ctx do
    {:ok, view, _html} = live(ctx.conn, ~p"/admin/events/#{ctx.event}/releases/#{ctx.release}")

    signup = signup_fixture(ctx.release, user_fixture(), %{ctx.tt.id => 2})
    signup_fixture(ctx.release, user_fixture(), %{ctx.tt.id => 1})

    # Stats are refreshed after a short debounce.
    :timer.sleep(600)
    html = render(view)

    assert has_element?(view, "#sign_ups-#{signup.id}")
    assert html =~ ~r/Signups.*?>\s*2\s*</s
    assert html =~ ~r/Tickets requested.*?>\s*3\s*</s

    {:ok, _} = Tiki.Releases.cancel_signup(Tiki.Accounts.Scope.for_user(signup.user), signup.id)
    :timer.sleep(600)
    html = render(view)

    refute has_element?(view, "#sign_ups-#{signup.id}")
    assert html =~ ~r/Signups.*?>\s*1\s*</s
    assert html =~ ~r/Tickets requested.*?>\s*1\s*</s
  end
end
