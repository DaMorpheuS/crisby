defmodule Cribzy.Zigbee.ASH.Randomize do
  @moduledoc false

  @sequence (
              Enum.reduce(0..255, {<<>>, 0x42}, fn _, {acc, rand} ->
                new_rand =
                  if Bitwise.band(rand, 1) == 0 do
                    Bitwise.bsr(rand, 1)
                  else
                    Bitwise.bxor(Bitwise.bsr(rand, 1), 0xB8)
                  end

                {acc <> <<rand>>, new_rand}
              end)
              |> elem(0)
            )

  def randomize(data) when byte_size(data) <= 256 do
    seq = binary_part(@sequence, 0, byte_size(data))

    Enum.zip(:binary.bin_to_list(data), :binary.bin_to_list(seq))
    |> Enum.map(fn {a, b} -> Bitwise.bxor(a, b) end)
    |> :erlang.list_to_binary()
  end

  def derandomize(data), do: randomize(data)
end
