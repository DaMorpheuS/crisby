defmodule Cribzy.Home.ZigbeeNetwork do
  use Ecto.Schema
  import Ecto.Changeset

  alias Cribzy.Home.EncryptedBinary

  schema "zigbee_networks" do
    field :coordinator_ieee, :integer
    field :pan_id, :integer
    field :extended_pan_id, :binary
    field :channel, :integer
    field :network_key, EncryptedBinary
    field :backup_json, :map
    field :status, :string, default: "inactive"
    field :ezsp_version, :integer
    field :stack_version, :integer

    has_many :devices, Cribzy.Home.ZigbeeDevice, foreign_key: :network_id

    timestamps(type: :utc_datetime)
  end

  def changeset(network, attrs) do
    network
    |> cast(attrs, [
      :coordinator_ieee,
      :pan_id,
      :extended_pan_id,
      :channel,
      :network_key,
      :backup_json,
      :status,
      :ezsp_version,
      :stack_version
    ])
    |> validate_required([:coordinator_ieee, :pan_id, :extended_pan_id, :channel, :network_key])
  end
end
