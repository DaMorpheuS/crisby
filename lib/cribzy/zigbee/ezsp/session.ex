defmodule Cribzy.Zigbee.EZSP.Session do
  @moduledoc false
  use GenServer

  alias Cribzy.Zigbee.ASH.Connection
  alias Cribzy.Zigbee.Config
  alias Cribzy.Zigbee.EZSP.{Commands, Frame, Types}

  @name __MODULE__
  @ezsp_protocol_version 13

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: Keyword.get(opts, :name, @name))
  end

  def incoming(data) do
    GenServer.cast(@name, {:incoming, data})
  end

  def command(name, params \\ <<>>, timeout \\ 10_000) do
    GenServer.call(@name, {:command, name, params}, timeout)
  end

  def info do
    GenServer.call(@name, :info)
  end

  @impl true
  def init(_opts) do
    {:ok,
     %{
       seq: 0,
       awaiting: %{},
       version: nil,
       eui64: nil,
       network_state: :unknown
     }}
  end

  @impl true
  def handle_call({:command, name, params}, from, state) do
    seq = state.seq
    payload = Frame.encode_request(seq, name, params)

    case Connection.send_ezsp(payload) do
      :ok ->
        awaiting = Map.put(state.awaiting, seq, {name, from})
        {:noreply, %{state | seq: rem(seq + 1, 256), awaiting: awaiting}}

      {:error, reason} ->
        {:reply, {:error, reason}, state}
    end
  end

  def handle_call(:info, _from, state) do
    {:reply,
     %{
       version: state.version,
       eui64: state.eui64,
       network_state: state.network_state
     }, state}
  end

  @impl true
  def handle_cast({:incoming, data}, state) do
    {seq, frame_id, payload} = Frame.decode(data)
    name = Commands.name(frame_id)

    if Config.trace?() or (name && Commands.callback?(frame_id)) do
      require Logger

      Logger.info(
        "[zigbee ezsp] frame seq=#{seq} id=0x#{Integer.to_string(frame_id, 16)} name=#{inspect(name)} len=#{byte_size(payload)}"
      )
    end

    case Map.pop(state.awaiting, seq) do
      {nil, _} ->
        {:noreply, dispatch_callback(name, payload, state)}

      {{expected_name, from}, awaiting} ->
        new_state = %{state | awaiting: awaiting}

        cond do
          name == :invalid_command ->
            GenServer.reply(from, {:error, {:invalid_command, payload}})
            {:noreply, new_state}

          name == expected_name ->
            GenServer.reply(from, {:ok, payload})
            {:noreply, new_state}

          true ->
            require Logger
            Logger.warning(
              "[zigbee ezsp] seq #{seq} expected #{expected_name}, got #{inspect(name)} (#{frame_id})"
            )

            GenServer.reply(from, {:ok, payload})
            {:noreply, new_state}
        end
    end
  end

  def ezsp_protocol_version, do: @ezsp_protocol_version

  defp dispatch_callback(:trust_center_join_handler, payload, state) do
    require Logger

    event =
      case payload do
        <<new_node_id::16-little, new_node_eui64::64-big, status, _policy, _parent::16-little>> ->
          %{
            type: :trust_center_join,
            nwk_address: new_node_id,
            ieee_address: new_node_eui64,
            status: status
          }

        other ->
          Logger.warning(
            "[zigbee ezsp] trust_center_join_handler payload parse failed: #{Base.encode16(other)}"
          )

          nil
      end

    if event do
      Logger.info(
        "[zigbee ezsp] trust_center_join ieee=#{Types.eui64_to_string(event.ieee_address)} status=#{event.status}"
      )

      broadcast(event)
      Cribzy.Zigbee.Coordinator.handle_join_event(event)
    end

    state
  end

  defp dispatch_callback(:incoming_message_handler, payload, state) do
    with {:ok, message} <- parse_incoming_message(payload) do
      Cribzy.Zigbee.Coordinator.handle_message(message)
    end

    state
  end

  defp dispatch_callback(:child_join_handler, payload, state) do
    require Logger

    case payload do
      <<_index, joining, child_id::16-little, child_eui64::64-big, _child_type>> when joining == 1 ->
        event = %{
          type: :child_join,
          nwk_address: child_id,
          ieee_address: child_eui64
        }

        Logger.info(
          "[zigbee ezsp] child_join ieee=#{Types.eui64_to_string(child_eui64)} nwk=0x#{Integer.to_string(child_id, 16)}"
        )

        broadcast(event)
        Cribzy.Zigbee.Coordinator.handle_join_event(event)

      _ ->
        Logger.debug("[zigbee ezsp] child_join ignored: #{Base.encode16(payload)}")
    end

    state
  end

  defp dispatch_callback(name, payload, state) do
    require Logger
    Logger.debug("[zigbee ezsp] ignored callback #{inspect(name)}: #{Base.encode16(payload)}")
    state
  end

  defp parse_incoming_message(payload) do
    <<
      _type,
      aps_rest::binary
    >> = payload

    {aps, rest} = Types.ApsFrame.decode(aps_rest)
    {message, _} = Types.decode_lv_bytes(rest)

    if aps.cluster_id == 0x0013 and aps.profile_id == 0x0000 do
      Cribzy.Zigbee.ZDO.Parser.parse_device_annce(message)
      |> case do
        {:ok, annce} -> {:ok, Map.put(annce, :aps, aps)}
        :error -> :error
      end
    else
      :error
    end
  rescue
    _ -> :error
  end

  defp broadcast(event) do
    Phoenix.PubSub.broadcast(Cribzy.PubSub, "zigbee:events", {:zigbee_event, event})
  end
end
