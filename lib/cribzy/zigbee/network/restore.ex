defmodule Cribzy.Zigbee.Network.Restore do
  @moduledoc false

  alias Cribzy.Zigbee.EZSP.{Session, Types}
  alias Cribzy.Zigbee.Network.{Backup, Form}

  def run(json) when is_binary(json) do
    with {:ok, backup} <- Jason.decode(json),
         {:ok, normalized} <- Backup.validate(backup),
         {:ok, _} <- apply_network(normalized) do
      {:ok, normalized}
    end
  end

  def run(%{} = backup) do
    with {:ok, normalized} <- Backup.validate(backup),
         {:ok, _} <- apply_network(normalized) do
      {:ok, normalized}
    end
  end

  defp apply_network(%{} = backup) do
    security = %Types.InitialSecurityState{network_key: backup.network_key}

    params = %Types.NetworkParameters{
      extended_pan_id: backup.extended_pan_id,
      pan_id: backup.pan_id,
      radio_tx_power: 0,
      radio_channel: backup.channel,
      join_method: 0,
      nwk_manager_id: 0,
      nwk_update_id: 0,
      channels: Types.NetworkParameters.channel_mask(backup.channel)
    }

    with {:ok, <<0>>} <-
           Session.command(
             :set_initial_security_state,
             Types.InitialSecurityState.encode(security)
           ),
         {:ok, <<0>>} <-
           Session.command(:form_network, Types.NetworkParameters.encode(params)) do
      Form.set_join_policies()
      {:ok, backup}
    else
      {:ok, <<status>>} -> {:error, {:restore_failed, status}}
      {:error, reason} -> {:error, reason}
    end
  end
end
