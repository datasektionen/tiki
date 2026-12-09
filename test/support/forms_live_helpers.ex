defmodule TikiWeb.FormsLiveHelpers do
  @moduledoc "Setup helpers for the form admin LiveView tests."

  alias Tiki.Repo

  @doc "Makes `user` an admin of the event's team and selects that team in the session."
  def as_team_admin(conn, user, event) do
    %Tiki.Teams.Membership{user_id: user.id, team_id: event.team_id, role: :admin}
    |> Repo.insert!()

    Plug.Test.init_test_session(conn, %{current_team_id: event.team_id})
  end
end
