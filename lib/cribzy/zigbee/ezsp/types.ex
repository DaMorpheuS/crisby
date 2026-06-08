defmodule Cribzy.Zigbee.EZSP.Types do
  @moduledoc false

  @type eui64 :: <<_::64>>

  def encode_u8(value), do: <<value>>
  def encode_u16_le(value), do: <<value::16-little>>
  def encode_u32_le(value), do: <<value::32-little>>
  def encode_i8(value), do: <<value::8-signed>>

  def encode_eui64(<<eui::64>>), do: <<eui::64-big>>
  def encode_eui64(eui) when is_integer(eui), do: <<eui::64-big>>

  def u64_to_binary(u64) when is_integer(u64), do: <<u64::64-big>>
  def u64_to_binary(<<_::64>> = bin) when byte_size(bin) == 8, do: bin

  def encode_lv_bytes(data) do
    len = byte_size(data)
    if len > 255, do: raise(ArgumentError, "LVBytes too long")
    <<len>> <> data
  end

  def encode_lv_list(items, encoder) when is_function(encoder, 1) do
    payload = Enum.map(items, encoder) |> IO.iodata_to_binary()
    encode_lv_bytes(payload)
  end

  def decode_u8(<<value, rest::binary>>), do: {value, rest}
  def decode_u16_le(<<value::16-little, rest::binary>>), do: {value, rest}
  def decode_u32_le(<<value::32-little, rest::binary>>), do: {value, rest}
  def decode_i8(<<value::8-signed, rest::binary>>), do: {value, rest}

  def decode_eui64(<<eui::64-big, rest::binary>>), do: {eui, rest}

  def decode_lv_bytes(<<len, data::binary-size(len), rest::binary>>),
    do: {data, rest}

  def eui64_to_string(eui64) do
    eui64
    |> u64_to_binary()
    |> Base.encode16(case: :lower)
    |> chunk_colon_hex()
  end

  defp chunk_colon_hex(hex) do
    hex
    |> String.graphemes()
    |> Enum.chunk_every(2)
    |> Enum.map_join(":", &Enum.join/1)
  end

  def string_to_eui64(str) do
    str
    |> String.replace(":", "")
    |> String.downcase()
    |> Base.decode16!(case: :mixed)
    |> then(fn bin ->
      <<eui::64>> = bin
      eui
    end)
  end

  defmodule NetworkParameters do
    @moduledoc false
    defstruct [
      :extended_pan_id,
      :pan_id,
      :radio_tx_power,
      :radio_channel,
      :join_method,
      :nwk_manager_id,
      :nwk_update_id,
      :channels
    ]

    def encode(%__MODULE__{} = params) do
      Cribzy.Zigbee.EZSP.Types.encode_eui64(params.extended_pan_id) <>
        Cribzy.Zigbee.EZSP.Types.encode_u16_le(params.pan_id) <>
        Cribzy.Zigbee.EZSP.Types.encode_i8(params.radio_tx_power) <>
        Cribzy.Zigbee.EZSP.Types.encode_u8(params.radio_channel) <>
        Cribzy.Zigbee.EZSP.Types.encode_u8(params.join_method) <>
        Cribzy.Zigbee.EZSP.Types.encode_u16_le(params.nwk_manager_id) <>
        Cribzy.Zigbee.EZSP.Types.encode_u8(params.nwk_update_id) <>
        Cribzy.Zigbee.EZSP.Types.encode_u32_le(params.channels)
    end

    def decode(data) do
      <<
        extended_pan_id::64-big,
        pan_id::16-little,
        radio_tx_power::8-signed,
        radio_channel,
        join_method,
        nwk_manager_id::16-little,
        nwk_update_id,
        channels::32-little,
        rest::binary
      >> = data

      {%__MODULE__{
         extended_pan_id: extended_pan_id,
         pan_id: pan_id,
         radio_tx_power: radio_tx_power,
         radio_channel: radio_channel,
         join_method: join_method,
         nwk_manager_id: nwk_manager_id,
         nwk_update_id: nwk_update_id,
         channels: channels
       }, rest}
    end

    def default(channel) do
      ext_pan = :crypto.strong_rand_bytes(8)
      <<pan_id::16>> = :crypto.strong_rand_bytes(2)

      %__MODULE__{
        extended_pan_id: ext_pan,
        pan_id: pan_id,
        radio_tx_power: 0,
        radio_channel: channel,
        join_method: 0,
        nwk_manager_id: 0,
        nwk_update_id: 0,
        channels: channel_mask(channel)
      }
    end

    def channel_mask(channel) do
      Bitwise.bsl(1, channel)
    end
  end

  defmodule InitialSecurityState do
    @moduledoc false
    @bitmask 0x0004

    defstruct [:network_key]

    def encode(%__MODULE__{network_key: key}) when byte_size(key) == 16 do
      <<
        @bitmask::16-little,
        key::binary-size(16),
        key::binary-size(16),
        0,
        0
      >>
    end

    def with_random_key do
      %__MODULE__{network_key: :crypto.strong_rand_bytes(16)}
    end
  end

  defmodule ApsFrame do
    @moduledoc false
    defstruct [
      :profile_id,
      :cluster_id,
      :source_endpoint,
      :destination_endpoint,
      :options,
      :group_id,
      :sequence
    ]

    def decode(data) do
      <<
        profile_id::16-little,
        cluster_id::16-little,
        source_endpoint,
        destination_endpoint,
        options::16-little,
        group_id::16-little,
        sequence,
        rest::binary
      >> = data

      {%__MODULE__{
         profile_id: profile_id,
         cluster_id: cluster_id,
         source_endpoint: source_endpoint,
         destination_endpoint: destination_endpoint,
         options: options,
         group_id: group_id,
         sequence: sequence
       }, rest}
    end
  end
end
