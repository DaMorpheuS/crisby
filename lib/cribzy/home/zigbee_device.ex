defmodule Cribzy.Home.ZigbeeDevice do
  use Ecto.Schema
  import Ecto.Changeset

  schema "zigbee_devices" do
    field :ieee_address, :integer
    field :nwk_address, :integer
    field :friendly_name, :string
    field :manufacturer, :string
    field :model, :string
    field :last_seen_at, :utc_datetime
    field :raw_descriptor, :map
    field :join_state, :string, default: "joined"

    belongs_to :network, Cribzy.Home.ZigbeeNetwork

    has_many :events, Cribzy.Home.ZigbeeEvent, foreign_key: :device_id

    timestamps(type: :utc_datetime)
  end

  def changeset(device, attrs) do
    device
    |> cast(attrs, [
      :ieee_address,
      :nwk_address,
      :friendly_name,
      :manufacturer,
      :model,
      :last_seen_at,
      :raw_descriptor,
      :join_state,
      :network_id
    ])
    |> validate_required([:ieee_address, :network_id])
    |> unique_constraint(:ieee_address)
  end
end
