defmodule Cribzy.Zigbee.EZSP.Frame do
  @moduledoc false

  alias Cribzy.Zigbee.EZSP.{Commands, Types}

  @doc """
  Build an EZSP v8 request frame.
  Format: [seq, 0x00, 0x01, frame_id_le, ...params]
  """
  @spec encode_request(non_neg_integer(), atom(), iodata()) :: binary()
  def encode_request(seq, command, params \\ <<>>) do
    frame_id = Commands.id(command)
    params = IO.iodata_to_binary(params)
    <<seq, 0x00, 0x01>> <> Types.encode_u16_le(frame_id) <> params
  end

  @doc """
  Parse an EZSP response or callback frame.
  Returns `{seq, frame_id, payload}`.
  """
  @spec decode(binary()) :: {non_neg_integer(), non_neg_integer(), binary()}
  def decode(<<seq, _a, _b, frame_id::16-little, payload::binary>>) do
    {seq, frame_id, payload}
  end

  def decode(data) do
    raise ArgumentError, "invalid EZSP frame: #{inspect(data)}"
  end
end
