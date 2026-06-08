defmodule Cribzy.Zigbee.Network.Form do
  @moduledoc false

  alias Cribzy.Zigbee.Config
  alias Cribzy.Zigbee.EZSP.{Session, Types}

  @policy_trust_center 0x03
  @allow_joins 0x03
  @allow_unsecured_rejoins 0x04

  def run(channel \\ Config.channel()) do
    security = Types.InitialSecurityState.with_random_key()
    params = Types.NetworkParameters.default(channel)

    with {:ok, <<0>>} <-
           Session.command(
             :set_initial_security_state,
             Types.InitialSecurityState.encode(security)
           ),
         {:ok, <<0>>} <-
           Session.command(:form_network, Types.NetworkParameters.encode(params)),
         :ok <- set_join_policies() do
      {:ok,
       %{
         channel: channel,
         pan_id: params.pan_id,
         extended_pan_id: params.extended_pan_id,
         network_key: security.network_key
       }}
    else
      {:ok, <<status>>} -> {:error, {:form_network_failed, status}}
      {:error, reason} -> {:error, reason}
    end
  end

  def set_join_policies do
    decision = Bitwise.bor(@allow_joins, @allow_unsecured_rejoins)
    params = Types.encode_u8(@policy_trust_center) <> Types.encode_u16_le(decision)

    case Session.command(:set_policy, params) do
      {:ok, <<0>>} -> :ok
      {:ok, <<status>>} -> {:error, {:set_policy_failed, status}}
      other -> other
    end
  end
end
