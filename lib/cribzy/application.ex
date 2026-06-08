defmodule Cribzy.Application do
  # See https://hexdocs.pm/elixir/Application.html
  # for more information on OTP Applications
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    children = [
      CribzyWeb.Telemetry,
      Cribzy.Repo,
      Cribzy.Vault,
      {DNSCluster, query: Application.get_env(:cribzy, :dns_cluster_query) || :ignore},
      {Phoenix.PubSub, name: Cribzy.PubSub},
      {Finch, name: Cribzy.Finch},
      Cribzy.Zigbee.Application,
      CribzyWeb.Endpoint
    ]

    # See https://hexdocs.pm/elixir/Supervisor.html
    # for other strategies and supported options
    opts = [strategy: :one_for_one, name: Cribzy.Supervisor]
    Supervisor.start_link(children, opts)
  end

  # Tell Phoenix to update the endpoint configuration
  # whenever the application is updated.
  @impl true
  def config_change(changed, _new, removed) do
    CribzyWeb.Endpoint.config_change(changed, removed)
    :ok
  end
end
