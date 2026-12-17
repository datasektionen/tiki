defmodule Tiki.Policy do
  @moduledoc """
  Who may do what. Actions are called as `:object_action`, e.g.
  `Tiki.Policy.authorize(:team_update, user, team)`.

  Rules (see `Tiki.Policy.Checks`):

    * `hive: "admin"` / `hive: "audit"`: a site-wide permission from Hive,
      looked up for the user. It ignores the object: a Hive admin may act on
      every team and event.
    * `team_role: role`: the user has `role` in the team of the given object
      (a team, or an event's team). Without an object it never matches.
    * `any_team_role: role`: the user has `role` in at least one team.

  Site-wide roles:

    * Hive `admin` may do everything.
    * Hive `audit` is read-only: it may see everything, but never change
      anything. Never give `audit` an action that writes or that acts as
      someone else.

  The current team in the session is only a choice of what to show, not a
  permission: always authorize against the team that owns the data.
  """
  use LetMe.Policy

  # Feature flags UI (/flags).
  object :flags do
    action :admin do
      allow hive: "admin"
    end
  end

  object :tiki do
    # Read access across all teams
    action :view_all do
      allow hive: "admin"
      allow hive: "audit"
    end

    # May open the admin pages at all (/admin). Any team member gets in;
    # each page still authorizes against its team or event.
    action :manage do
      allow hive: "admin"
      allow hive: "audit"
      allow any_team_role: :admin
      allow any_team_role: :member
    end
  end

  object :user do
    # Create, edit and delete user accounts, and log in as another user.
    action :manage do
      allow hive: "admin"
    end
  end

  object :event do
    # See an event's admin pages and data (attendees, answers, orders).
    action :view do
      allow hive: "admin"
      allow hive: "audit"
      allow team_role: :admin
      allow team_role: :member
    end

    # Change an existing event and what belongs to it (ticket types, forms,
    # promo codes, check-in).
    action :manage do
      allow hive: "admin"
      allow team_role: :admin
      allow team_role: :member
    end

    # Create events for a team: team admins only.
    action :create do
      allow hive: "admin"
      allow team_role: :admin
    end
  end

  object :team do
    # Manage any team from /admin/teams: its members page and deleting it.
    action :admin do
      allow hive: "admin"
    end

    action :create do
      allow hive: "admin"
    end

    # List all teams (/admin/teams).
    action :view_all do
      allow hive: "admin"
      allow hive: "audit"
    end

    # See a team and its members; also required to select it as the
    # current team.
    action :read do
      allow hive: "admin"
      allow hive: "audit"
      allow team_role: :admin
      allow team_role: :member
    end

    # Edit a team and manage its memberships.
    action :update do
      allow hive: "admin"
      allow team_role: :admin
    end

    # Pick any team on the team picker, not only one's own.
    action :assume_all do
      allow hive: "admin"
      allow hive: "audit"
    end
  end

  object :report do
    # Financial reports, used by the organisation's auditors.
    action :generate do
      allow hive: "admin"
      allow hive: "audit"
    end
  end
end
