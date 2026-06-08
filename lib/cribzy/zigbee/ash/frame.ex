defmodule Cribzy.Zigbee.ASH.Frame do
  @moduledoc false

  alias Cribzy.Zigbee.ASH.{CRC, Randomize}

  @flag 0x7E
  @escape 0x7D
  @escape_xor 0x20
  @cancel 0x1A

  @reserved MapSet.new([0x7E, 0x7D, 0x11, 0x13, 0x18, 0x1A])

  defmodule Data do
    defstruct [:frm_num, :re_tx, :ack_num, :payload]

    @type t :: %__MODULE__{
            frm_num: 0..7,
            re_tx: boolean(),
            ack_num: 0..7,
            payload: binary()
          }
  end

  defmodule Ack do
    defstruct [:ack_num, res: 0, ncp_ready: 0]

    @type t :: %__MODULE__{ack_num: 0..7, res: 0..1, ncp_ready: 0..1}
  end

  defmodule Nak do
    defstruct [:ack_num, res: 0, ncp_ready: 0]

    @type t :: %__MODULE__{ack_num: 0..7, res: 0..1, ncp_ready: 0..1}
  end

  defmodule Rst do
    defstruct []
  end

  defmodule RStack do
    defstruct [:version, :reset_code]

    @type t :: %__MODULE__{version: byte(), reset_code: byte()}
  end

  defmodule Error do
    defstruct [:version, :reset_code]

    @type t :: %__MODULE__{version: byte(), reset_code: byte()}
  end

  @type frame :: Data.t() | Ack.t() | Nak.t() | Rst.t() | RStack.t() | Error.t()

  @doc "Encode an ASH frame to on-wire bytes including flag delimiters."
  @spec encode(frame()) :: binary()
  def encode(%Data{} = frame) do
    control =
      0
      |> Bitwise.bor(Bitwise.bsl(frame.frm_num, 4))
      |> Bitwise.bor(if(frame.re_tx, do: Bitwise.bsl(1, 3), else: 0))
      |> Bitwise.bor(frame.ack_num)

    body = <<control>> <> Randomize.randomize(frame.payload)
    stuff_and_flag(body)
  end

  def encode(%Ack{ack_num: ack_num, res: res, ncp_ready: ncp_ready}) do
    control =
      0x80
      |> Bitwise.bor(Bitwise.bsl(res, 4))
      |> Bitwise.bor(Bitwise.bsl(ncp_ready, 3))
      |> Bitwise.bor(ack_num)
    stuff_and_flag(<<control>>)
  end

  def encode(%Nak{ack_num: ack_num, res: res, ncp_ready: ncp_ready}) do
    control =
      0xA0
      |> Bitwise.bor(Bitwise.bsl(res, 4))
      |> Bitwise.bor(Bitwise.bsl(ncp_ready, 3))
      |> Bitwise.bor(ack_num)
    stuff_and_flag(<<control>>)
  end

  def encode(%Rst{}) do
    <<@cancel>> <> stuff_and_flag(<<0xC0>>)
  end

  def encode(%RStack{version: version, reset_code: reset_code}) do
    control = 0xC1
    stuff_and_flag(<<control, version, reset_code>>)
  end

  def encode(%Error{version: version, reset_code: reset_code}) do
    control = 0xC2
    stuff_and_flag(<<control, version, reset_code>>)
  end

  @doc "Parse unstuffed frame bytes (control + payload + crc)."
  @spec decode(binary()) :: {:ok, frame()} | {:error, term()}
  def decode(data) when byte_size(data) < 3, do: {:error, :too_short}

  def decode(data) do
    payload = binary_part(data, 0, byte_size(data) - 2)
    crc = binary_part(data, byte_size(data) - 2, 2)

    if CRC.compute(payload) != crc do
      {:error, :invalid_crc}
    else
      parse_payload(payload)
    end
  end

  @doc "Extract complete frames from a receive buffer."
  @spec extract_frames(binary()) :: {[frame()], binary()}
  def extract_frames(buffer) do
    do_extract_frames(buffer, [])
  end

  defp do_extract_frames(buffer, acc) do
    case :binary.match(buffer, <<@flag>>) do
      {idx, _} when idx > 0 ->
        frame_bytes =
          buffer
          |> binary_part(0, idx)
          |> normalize_frame_bytes()

        rest = binary_part(buffer, idx + 1, byte_size(buffer) - idx - 1)

        case unstuff(frame_bytes) do
          {:ok, unstuffed} ->
            case decode(unstuffed) do
              {:ok, frame} -> do_extract_frames(rest, [frame | acc])
              {:error, _} -> do_extract_frames(rest, acc)
            end

          {:error, _} ->
            do_extract_frames(rest, acc)
        end

      _ ->
        {Enum.reverse(acc), buffer}
    end
  end

  defp parse_payload(<<control, rest::binary>>) do
    cond do
      Bitwise.band(control, 0x80) == 0 ->
        {:ok,
         %Data{
           frm_num: Bitwise.bsr(Bitwise.band(control, 0x70), 4),
           re_tx: Bitwise.band(control, 0x08) != 0,
           ack_num: Bitwise.band(control, 0x07),
           payload: Randomize.derandomize(rest)
         }}

      Bitwise.band(control, 0xE0) == 0x80 ->
        {:ok,
         %Ack{
           res: Bitwise.bsr(Bitwise.band(control, 0x10), 4),
           ncp_ready: Bitwise.bsr(Bitwise.band(control, 0x08), 3),
           ack_num: Bitwise.band(control, 0x07)
         }}

      Bitwise.band(control, 0xE0) == 0xA0 ->
        {:ok,
         %Nak{
           res: Bitwise.bsr(Bitwise.band(control, 0x10), 4),
           ncp_ready: Bitwise.bsr(Bitwise.band(control, 0x08), 3),
           ack_num: Bitwise.band(control, 0x07)
         }}

      control == 0xC0 ->
        {:ok, %Rst{}}

      control == 0xC1 and byte_size(rest) >= 2 ->
        <<version, reset_code>> = rest
        {:ok, %RStack{version: version, reset_code: reset_code}}

      control == 0xC2 and byte_size(rest) >= 2 ->
        <<version, reset_code>> = rest
        {:ok, %Error{version: version, reset_code: reset_code}}

      true ->
        {:error, {:unknown_control, control}}
    end
  end

  defp strip_leading_cancel(<<@cancel, rest::binary>>), do: strip_leading_cancel(rest)
  defp strip_leading_cancel(data), do: data

  # ZBT-2 and similar sticks may emit bootloader noise before the real ASH frame.
  defp normalize_frame_bytes(bytes) do
    bytes
    |> strip_to_last_cancel()
    |> strip_leading_cancel()
  end

  defp strip_to_last_cancel(bytes) do
    case find_last_byte(bytes, @cancel) do
      nil -> bytes
      pos -> binary_part(bytes, pos, byte_size(bytes) - pos)
    end
  end

  defp find_last_byte(data, target) do
    data
    |> :binary.bin_to_list()
    |> Enum.with_index()
    |> Enum.reduce(nil, fn
      {^target, idx}, _ -> idx
      _, acc -> acc
    end)
  end

  defp stuff_and_flag(body) do
    crc = CRC.compute(body)
    stuff(body <> crc) <> <<@flag>>
  end

  defp stuff(data) do
    for <<byte <- data>>, reduce: <<>> do
      acc ->
        if MapSet.member?(@reserved, byte) do
          acc <> <<@escape, Bitwise.bxor(byte, @escape_xor)>>
        else
          acc <> <<byte>>
        end
    end
  end

  defp unstuff(data) do
    unstuff(data, <<>>, false)
  end

  defp unstuff(<<>>, acc, false), do: {:ok, acc}

  defp unstuff(<<@escape, byte, rest::binary>>, acc, false) do
    unstuff(rest, acc <> <<Bitwise.bxor(byte, @escape_xor)>>, false)
  end

  defp unstuff(<<byte, rest::binary>>, acc, false) do
    unstuff(rest, acc <> <<byte>>, false)
  end

  defp unstuff(_, _, true), do: {:error, :truncated_escape}
end
