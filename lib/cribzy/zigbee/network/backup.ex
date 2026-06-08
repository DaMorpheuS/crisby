defmodule Cribzy.Zigbee.Network.Backup do
  @moduledoc false

  @open_backup_version 1
  @min_ezsp_version 12

  def export(%{} = network) do
    %{
      "metadata" => %{
        "format" => "zigbee/open-coordinator-backup",
        "version" => @open_backup_version,
        "source" => "cribzy",
        "internal" => %{
          "ezspVersion" => 13
        }
      },
      "stack_specific" => %{
        "ezsp" => %{
          "version" => 13
        }
      },
      "coordinator_ieee" => ieee_to_hex(network.coordinator_ieee),
      "pan_id" => network.pan_id,
      "extended_pan_id" => ext_pan_to_hex(network.extended_pan_id),
      "channel" => network.channel,
      "network_key" => key_to_list(network.network_key)
    }
  end

  def validate(%{"metadata" => %{"format" => "zigbee/open-coordinator-backup"}} = backup) do
    with :ok <- validate_version(backup),
         :ok <- validate_ezsp_stack(backup) do
      {:ok, normalize(backup)}
    end
  end

  def validate(_), do: {:error, :invalid_format}

  defp validate_version(%{"metadata" => %{"version" => @open_backup_version}}), do: :ok
  defp validate_version(_), do: {:error, :unsupported_backup_version}

  defp validate_ezsp_stack(%{"stack_specific" => %{"ezsp" => ezsp}}) when is_map(ezsp) do
    version = get_in(ezsp, ["version"]) || get_in(ezsp, ["ezspVersion"])

    if is_integer(version) and version >= @min_ezsp_version do
      :ok
    else
      {:error, :not_ember_stack}
    end
  end

  defp validate_ezsp_stack(_), do: {:error, :not_ember_stack}

  defp normalize(backup) do
    %{
      coordinator_ieee: parse_ieee(backup["coordinator_ieee"]),
      pan_id: parse_pan_id(backup["pan_id"]),
      extended_pan_id: parse_ext_pan(backup["extended_pan_id"]),
      channel: backup["channel"],
      network_key: parse_key(backup["network_key"])
    }
  end

  defp parse_pan_id(id) when is_integer(id), do: id

  defp parse_pan_id("0x" <> hex), do: String.to_integer(hex, 16)
  defp parse_pan_id(hex) when is_binary(hex), do: String.to_integer(hex, 16)

  defp ieee_to_hex(ieee) when is_integer(ieee) do
    ieee
    |> Integer.to_string(16)
    |> String.pad_leading(16, "0")
    |> String.upcase()
    |> chunk_pairs()
  end

  defp ieee_to_hex(<<_::64>> = ieee) when byte_size(ieee) == 8 do
    ieee |> Base.encode16(case: :upper) |> chunk_pairs()
  end

  defp ext_pan_to_hex(ext_pan) when is_binary(ext_pan) and byte_size(ext_pan) == 8 do
    ext_pan |> Base.encode16(case: :upper) |> chunk_pairs()
  end

  defp ext_pan_to_hex(ext_pan) when is_integer(ext_pan) do
    ext_pan
    |> Integer.to_string(16)
    |> String.pad_leading(16, "0")
    |> String.upcase()
    |> chunk_pairs()
  end

  defp key_to_list(key) when is_binary(key), do: :binary.bin_to_list(key)

  defp parse_ieee(hex) when is_binary(hex) do
    hex
    |> String.replace(":", "")
    |> String.downcase()
    |> Base.decode16!(case: :mixed)
    |> then(fn <<eui::64>> -> eui end)
  end

  defp parse_ext_pan(hex) when is_binary(hex) do
    hex
    |> String.replace(":", "")
    |> String.downcase()
    |> Base.decode16!(case: :mixed)
  end

  defp parse_key(list) when is_list(list), do: :binary.list_to_bin(list)

  defp chunk_pairs(hex) do
    hex
    |> String.graphemes()
    |> Enum.chunk_every(2)
    |> Enum.map_join(":", &Enum.join/1)
  end
end
