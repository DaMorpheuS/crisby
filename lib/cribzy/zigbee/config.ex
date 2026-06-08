defmodule Cribzy.Zigbee.Config do
  @moduledoc false

  @defaults [
    enabled: true,
    mock: false,
    trace: false,
    serial_port: nil,
    baud_rate: 460_800,
    flow_control: :hardware,
    channel: 15,
    permit_join_default_seconds: 60
  ]

  def get(key, default \\ nil) do
    Application.get_env(:cribzy, Cribzy.Zigbee, [])
    |> Keyword.get(key, default || Keyword.get(@defaults, key))
  end

  def enabled?, do: get(:enabled)
  def mock?, do: get(:mock)
  def trace?, do: get(:trace)
  def serial_port, do: get(:serial_port) || detect_serial_port()
  def baud_rate, do: get(:baud_rate)
  def flow_control, do: get(:flow_control)
  def channel, do: get(:channel)
  def permit_join_default_seconds, do: get(:permit_join_default_seconds)

  @doc """
  Best-effort detection of a connected Zigbee coordinator by-id path.
  """
  def detect_serial_port do
    by_id = "/dev/serial/by-id"

    patterns = [
      "usb-Nabu_Casa_ZBT-2_*",
      "usb-ITEAD_Sonoff_*"
    ]

    if File.dir?(by_id) do
      patterns
      |> Enum.flat_map(&Path.wildcard(Path.join(by_id, &1)))
      |> Enum.find(&File.exists?/1)
    end
  end

  def hardware_present?, do: is_binary(detect_serial_port())

  def uart_opts do
    [speed: baud_rate(), active: false, flow_control: flow_control()]
  end
end
