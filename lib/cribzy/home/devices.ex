defmodule Cribzy.Home.Devices do
  @moduledoc """
  Context for Zigbee device and network persistence.
  """

  import Ecto.Query, warn: false

  alias Cribzy.Repo
  alias Cribzy.Home.{ZigbeeDevice, ZigbeeEvent, ZigbeeNetwork}
  alias Cribzy.Zigbee.EZSP.Types

  def get_active_network do
    from(n in ZigbeeNetwork, where: n.status == "active", limit: 1)
    |> Repo.one()
  end

  def upsert_network(attrs) do
    case get_active_network() do
      nil ->
        %ZigbeeNetwork{}
        |> ZigbeeNetwork.changeset(Map.put(attrs, :status, "active"))
        |> Repo.insert()

      network ->
        network
        |> ZigbeeNetwork.changeset(attrs)
        |> Repo.update()
    end
  end

  def list_devices do
    from(d in ZigbeeDevice, order_by: [desc: d.last_seen_at, desc: d.inserted_at])
    |> Repo.all()
  end

  def get_device_by_ieee(ieee) when is_integer(ieee) do
    Repo.get_by(ZigbeeDevice, ieee_address: ieee)
  end

  def upsert_device(attrs) do
    ieee = attrs[:ieee_address] || attrs["ieee_address"]

    case get_device_by_ieee(ieee) do
      nil ->
        %ZigbeeDevice{}
        |> ZigbeeDevice.changeset(attrs)
        |> Repo.insert()

      device ->
        device
        |> ZigbeeDevice.changeset(attrs)
        |> Repo.update()
    end
  end

  def record_event(event_type, payload, device_id \\ nil) do
    %ZigbeeEvent{}
    |> ZigbeeEvent.changeset(%{
      event_type: to_string(event_type),
      payload: payload,
      device_id: device_id
    })
    |> Repo.insert()
  end

  def list_recent_events(limit \\ 50) do
    from(e in ZigbeeEvent,
      order_by: [desc: e.inserted_at],
      limit: ^limit,
      preload: [:device]
    )
    |> Repo.all()
  end

  def format_ieee(ieee), do: Types.eui64_to_string(ieee)
end
