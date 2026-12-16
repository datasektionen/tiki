defmodule Tiki.Application do
  # See https://hexdocs.pm/elixir/Application.html
  # for more information on OTP Applications
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    oban_config = Application.fetch_env!(:tiki, Oban)
    metrics_port = Application.get_env(:tiki, :metrics_port, 9001)
    permission_service = Application.get_env(:tiki, :permission_service_module, Tiki.Hive)

    topology = [
      strategy: LibclusterPostgres.Strategy,
      config: Tiki.Repo.config()
    ]

    children =
      [
        # Start the PromEx metrics exporter and telemetry
        Tiki.PromEx,
        # Start the Ecto repository
        Tiki.Repo,
        # Start Oban
        {Oban, oban_config},
        # Start the PubSub system
        {Phoenix.PubSub, name: Tiki.PubSub},
        Tiki.Presence,
        # Start Finch
        {Finch, name: Tiki.Finch},
        # Caches merged Tailwind classes for components
        TwMerge.Cache,
        # Start the Endpoint (http/https)
        TikiWeb.Endpoint,
        {Cluster.Supervisor, [[app: topology]]},
        # Start the PromEx plug endpoint
        {Bandit, plug: TikiWeb.MetricsPlug, port: metrics_port},
        # Start processes required for order handling
        Tiki.OrderHandler.Supervisor,
        # Start the permission service (Hive or mock in tests)
        permission_service
      ] ++ Enum.concat([stripe_webhook_listener(), oidc_provider_worker()])

    opts = [strategy: :one_for_one, name: Tiki.Supervisor]
    Supervisor.start_link(children, opts)
  end

  # Tell Phoenix to update the endpoint configuration
  # whenever the application is updated.
  @impl true
  def config_change(changed, _new, removed) do
    TikiWeb.Endpoint.config_change(changed, removed)
    :ok
  end

  defp oidc_provider_worker do
    if Application.get_env(:tiki, :env_test) do
      []
    else
      oidc_config =
        Application.get_env(:tiki, Oidcc.ProviderConfiguration, [])
        |> Enum.into(%{name: Tiki.OpenIdConfigurationProvider, backoff_type: :exponential})

      # Start the OIDC provider configuration worker (fetches the OIDC connect configuration)
      [{Oidcc.ProviderConfiguration.Worker, oidc_config}]
    end
  end

  defp stripe_webhook_listener do
    if Application.get_env(:tiki, :dev_routes) do
      port = Application.fetch_env!(:tiki, TikiWeb.Endpoint)[:http][:port]
      [{Tiki.Stripe.WebhookListener, forward_to: "http://localhost:#{port}/stripe/webhook"}]
    else
      []
    end
  end
end
