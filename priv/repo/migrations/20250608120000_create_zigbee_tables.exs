defmodule Cribzy.Repo.Migrations.CreateZigbeeTables do
  use Ecto.Migration

  def change do
    create table(:zigbee_networks) do
      add :coordinator_ieee, :bigint, null: false
      add :pan_id, :integer, null: false
      add :extended_pan_id, :binary, null: false
      add :channel, :integer, null: false
      add :network_key, :binary, null: false
      add :backup_json, :map
      add :status, :string, null: false, default: "inactive"
      add :ezsp_version, :integer
      add :stack_version, :integer

      timestamps(type: :utc_datetime)
    end

    create table(:zigbee_devices) do
      add :ieee_address, :bigint, null: false
      add :nwk_address, :integer
      add :friendly_name, :string
      add :manufacturer, :string
      add :model, :string
      add :last_seen_at, :utc_datetime
      add :raw_descriptor, :map
      add :join_state, :string, null: false, default: "joined"
      add :network_id, references(:zigbee_networks, on_delete: :delete_all), null: false

      timestamps(type: :utc_datetime)
    end

    create unique_index(:zigbee_devices, [:ieee_address])

    create table(:zigbee_events) do
      add :event_type, :string, null: false
      add :payload, :map
      add :device_id, references(:zigbee_devices, on_delete: :nilify_all)

      timestamps(type: :utc_datetime, updated_at: false)
    end

    create index(:zigbee_events, [:inserted_at])
  end
end
