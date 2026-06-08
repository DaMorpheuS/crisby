defmodule Cribzy.Zigbee.ZDO.Parser do
  @moduledoc false

  @device_annce_cluster 0x0013

  def parse_device_annce(<<nwk::16-little, ieee::64-big, _capability>>) do
    {:ok,
     %{
       type: :device_annce,
       nwk_address: nwk,
       ieee_address: ieee,
       cluster: @device_annce_cluster
     }}
  end

  def parse_device_annce(_), do: :error
end
