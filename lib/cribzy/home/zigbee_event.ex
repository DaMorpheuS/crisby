defmodule Cribzy.Home.ZigbeeEvent do
  use Ecto.Schema
  import Ecto.Changeset

  schema "zigbee_events" do
    field :event_type, :string
    field :payload, :map

    belongs_to :device, Cribzy.Home.ZigbeeDevice

    timestamps(type: :utc_datetime, updated_at: false)
  end

  def changeset(event, attrs) do
    event
    |> cast(attrs, [:event_type, :payload, :device_id])
    |> validate_required([:event_type])
  end
end
