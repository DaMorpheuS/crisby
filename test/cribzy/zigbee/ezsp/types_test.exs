defmodule Cribzy.Zigbee.EZSP.TypesTest do
  use ExUnit.Case, async: true

  alias Cribzy.Zigbee.EZSP.Types
  alias Cribzy.Zigbee.EZSP.Types.NetworkParameters

  test "NetworkParameters.encode accepts binary extended_pan_id from default/1" do
    params = NetworkParameters.default(15)
    assert is_binary(params.extended_pan_id)
    assert byte_size(params.extended_pan_id) == 8

    encoded = NetworkParameters.encode(params)
    assert byte_size(encoded) == 20

    {decoded, ""} = NetworkParameters.decode(encoded)
    assert decoded.pan_id == params.pan_id
    assert decoded.radio_channel == 15
    assert Types.u64_to_binary(decoded.extended_pan_id) == params.extended_pan_id
  end

  test "NetworkParameters.encode accepts integer extended_pan_id from decode/1" do
    params = %NetworkParameters{
      extended_pan_id: 0x0011223344556677,
      pan_id: 0xBEEF,
      radio_tx_power: 0,
      radio_channel: 11,
      join_method: 0,
      nwk_manager_id: 0,
      nwk_update_id: 0,
      channels: NetworkParameters.channel_mask(11)
    }

    encoded = NetworkParameters.encode(params)
    {decoded, ""} = NetworkParameters.decode(encoded)
    assert decoded.extended_pan_id == 0x0011223344556677
  end

  test "eui64_to_string formats integer and binary values" do
    assert Types.eui64_to_string(0x79236CFEFFAC56E4) == "79:23:6c:fe:ff:ac:56:e4"

    bin = Base.decode16!("79236CFEFFAC56E4", case: :mixed)
    assert Types.eui64_to_string(bin) == "79:23:6c:fe:ff:ac:56:e4"
  end
end
