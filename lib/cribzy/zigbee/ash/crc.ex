defmodule Cribzy.Zigbee.ASH.CRC do
  @moduledoc false

  @poly 0x1021

  @doc """
  XMODEM CRC-16 matching Python `binascii.crc_hqx(data, 0xFFFF)`.
  """
  @spec compute(binary()) :: <<_::16>>
  def compute(data) do
    crc =
      for <<byte <- data>>, reduce: 0xFFFF do
        crc ->
          crc = Bitwise.bxor(crc, Bitwise.bsl(byte, 8))

          for _ <- 1..8, reduce: crc do
            c ->
              if Bitwise.band(c, 0x8000) != 0 do
                Bitwise.bxor(Bitwise.band(Bitwise.bsl(c, 1), 0xFFFF), @poly)
              else
                Bitwise.band(Bitwise.bsl(c, 1), 0xFFFF)
              end
          end
      end

    <<crc::16-big>>
  end
end
