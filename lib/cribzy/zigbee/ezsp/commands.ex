defmodule Cribzy.Zigbee.EZSP.Commands do
  @moduledoc false

  @commands %{
    version: 0x0000,
    invalid_command: 0x0058,
    network_init: 0x0017,
    network_state: 0x0018,
    form_network: 0x001E,
    permit_joining: 0x0022,
    get_eui64: 0x0026,
    get_network_parameters: 0x0028,
    set_policy: 0x0055,
    set_initial_security_state: 0x0068,
    get_current_security_state: 0x0069,
    trust_center_join_handler: 0x0024,
    incoming_message_handler: 0x0045,
    child_join_handler: 0x0023,
    stack_status_handler: 0x0019
  }

  @callback_ids Map.new(@commands, fn {k, v} -> {v, k} end)

  def id(name) when is_atom(name), do: Map.fetch!(@commands, name)
  def name(id), do: Map.get(@callback_ids, id)

  def command?(id), do: Map.has_key?(@callback_ids, id)
  def callback?(id), do: Map.has_key?(@callback_ids, id) and id in callback_ids()

  def callback_ids do
    [
      0x0019,
      0x0023,
      0x0024,
      0x0045
    ]
  end
end
