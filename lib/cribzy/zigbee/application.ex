defmodule Cribzy.Zigbee.Application do
  @moduledoc false
  use Supervisor

  alias Cribzy.Zigbee.Config

  def start_link(init_arg) do
    Supervisor.start_link(__MODULE__, init_arg, name: __MODULE__)
  end

  @impl true
  def init(_init_arg) do
    if Config.enabled?() do
      transport =
        if Config.mock?() do
          Cribzy.Zigbee.MockTransport
        else
          Cribzy.Zigbee.SerialPort
        end

      children = [
        transport,
        Cribzy.Zigbee.ASH.Connection,
        Cribzy.Zigbee.EZSP.Session,
        Cribzy.Zigbee.Registry,
        Cribzy.Zigbee.Coordinator
      ]

      Supervisor.init(children, strategy: :one_for_all)
    else
      Supervisor.init([], strategy: :one_for_one)
    end
  end
end
