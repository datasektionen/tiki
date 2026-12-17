defmodule TikiWeb.AdminLive.Team.MemberComponents do
  @moduledoc """
  A team's slug and member list, the same for local and Hive teams.
  """
  use TikiWeb, :html

  import TikiWeb.Component.Alert
  import TikiWeb.Component.Badge
  import TikiWeb.Component.Tooltip

  attr :team, :map, required: true

  def hive_badge(assigns) do
    ~H"""
    <.badge :if={@team.membership_source == :hive} variant="secondary">
      {gettext("Hive slug:")}&nbsp;<span class="font-mono">{@team.slug}</span>
    </.badge>
    """
  end

  @doc """
  Members from `Tiki.Teams.list_members/1` or `list_hive_members/1`:
  `{:ok, members}`, or `{:error, reason}` when Hive could not be reached.
  """
  attr :id, :string, required: true
  attr :members, :any, required: true
  attr :source, :atom, required: true, values: [:local, :hive]
  slot :action, doc: "receives the member"

  def members_table(%{members: {:error, _}} = assigns) do
    ~H"""
    <.alert id={@id} variant="destructive">
      <.alert_title>{gettext("Hive could not be reached")}</.alert_title>
      <.alert_description>{gettext("Members cannot be listed right now.")}</.alert_description>
    </.alert>
    """
  end

  def members_table(%{members: {:ok, members}} = assigns) do
    assigns = assign(assigns, :rows, members)

    ~H"""
    <p class="mb-2 text-sm text-muted-foreground">
      <%= if @source == :hive do %>
        {ngettext("1 member from Hive", "%{count} members from Hive", length(@rows))}
      <% else %>
        {ngettext("1 Tiki-managed member", "%{count} Tiki-managed members", length(@rows))}
      <% end %>
    </p>
    <.table id={@id} rows={@rows} row_id={&"#{@id}-#{(&1.user && &1.user.id) || &1.kth_id}"}>
      <:col :let={member} label={gettext("User")}>
        <.member_name id={"#{@id}-kth-id-#{member.kth_id}"} member={member} />
      </:col>
      <:col :let={member} label={gettext("Role")}>{member.role}</:col>
      <:action :let={member} :for={action <- @action}>{render_slot(action, member)}</:action>
      <:empty>{gettext("No members")}</:empty>
    </.table>
    """
  end

  @doc "The member's name, or their KTH ID when they have no Tiki account."
  attr :id, :string, required: true, doc: "for the KTH ID tooltip"
  attr :member, :map, required: true

  def member_name(assigns) do
    ~H"""
    <span :if={@member.user}>{@member.user.full_name || @member.user.email}</span>
    <.tooltip :if={!@member.user} id={"#{@id}-trigger"}>
      <span class="font-mono text-muted-foreground">{@member.kth_id}</span>
      <.tooltip_content id={@id} side="right" class="px-4 py-2 whitespace-nowrap">
        {gettext("KTH ID, no Tiki account yet")}
      </.tooltip_content>
    </.tooltip>
    """
  end
end
