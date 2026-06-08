defmodule Cribzy.Zigbee.Network.BackupTest do
  use ExUnit.Case, async: true

  alias Cribzy.Zigbee.Network.Backup

  test "validate accepts ember open coordinator backup" do
    backup = %{
      "metadata" => %{
        "format" => "zigbee/open-coordinator-backup",
        "version" => 1,
        "internal" => %{"ezspVersion" => 13}
      },
      "stack_specific" => %{"ezsp" => %{"version" => 13}},
      "coordinator_ieee" => "00124B0012345678",
      "pan_id" => "0x1234",
      "extended_pan_id" => "0011223344556677",
      "channel" => 15,
      "network_key" => Enum.to_list(:binary.bin_to_list(:crypto.strong_rand_bytes(16)))
    }

    assert {:ok, normalized} = Backup.validate(backup)
    assert normalized.channel == 15
    assert byte_size(normalized.network_key) == 16
  end

  test "validate rejects non-ember backup" do
    backup = %{
      "metadata" => %{"format" => "zigbee/open-coordinator-backup", "version" => 1},
      "stack_specific" => %{},
      "coordinator_ieee" => "00124B0012345678",
      "pan_id" => "0x1234",
      "extended_pan_id" => "0011223344556677",
      "channel" => 15,
      "network_key" => [0 | List.duplicate(0, 15)]
    }

    assert {:error, :not_ember_stack} = Backup.validate(backup)
  end

  test "export formats coordinator ieee and extended pan id" do
    coordinator = 0x79236CFEFFAC56E4
    ext_pan = Base.decode16!("AABBCCDDEEFF0011", case: :mixed)

    exported =
      Backup.export(%{
        coordinator_ieee: coordinator,
        pan_id: 0x1234,
        extended_pan_id: ext_pan,
        channel: 15,
        network_key: :crypto.strong_rand_bytes(16)
      })

    assert exported["coordinator_ieee"] == "79:23:6C:FE:FF:AC:56:E4"
    assert exported["extended_pan_id"] == "AA:BB:CC:DD:EE:FF:00:11"
    assert exported["pan_id"] == 0x1234
  end
end
