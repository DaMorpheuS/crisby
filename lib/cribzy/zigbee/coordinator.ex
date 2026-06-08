defmodule Cribzy.Zigbee.Coordinator do
  @moduledoc false
  use GenServer

  alias Cribzy.Home.Devices
  alias Cribzy.Zigbee.{Config, Registry}
  alias Cribzy.Zigbee.ASH.Connection
  alias Cribzy.Zigbee.EZSP.{Session, Types}
  alias Cribzy.Zigbee.Network.{Backup, Form, Restore}

  @name __MODULE__

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: @name)
  end

  def status do
    case Process.whereis(@name) do
      nil -> default_status()
      _pid -> GenServer.call(@name, :status)
    end
  end

  def bootstrap(opts \\ []) do
    call(:bootstrap, opts, 60_000)
  end

  def permit_join(seconds \\ Config.permit_join_default_seconds()) do
    call(:permit_join, seconds)
  end

  def restore_backup(json) when is_binary(json) do
    call(:restore_backup, json, 60_000)
  end

  defp call(message, arg, timeout \\ 5_000) do
    case Process.whereis(@name) do
      nil -> {:error, :zigbee_disabled}
      _pid -> GenServer.call(@name, {message, arg}, timeout)
    end
  end

  defp default_status do
    %{
      registry: %{
        connection: :disconnected,
        network_state: :unknown,
        permit_join_until: nil,
        coordinator_ieee: nil,
        ezsp_version: nil,
        pan_id: nil,
        channel: nil,
        last_error: nil
      },
      devices: [],
      events: []
    }
  end

  def handle_join_event(event) do
    GenServer.cast(@name, {:join_event, event})
  end

  def handle_message(message) do
    GenServer.cast(@name, {:message, message})
  end

  @impl true
  def init(_opts) do
    if Config.enabled?() do
      send(self(), :startup)
    end

    {:ok, %{network_id: nil, permit_join_timer: nil}}
  end

  @impl true
  def handle_info(:startup, state) do
    send(self(), {:bootstrap, %{auto: true}})
    {:noreply, state}
  end

  def handle_info({:bootstrap, opts}, state) do
    case do_bootstrap(opts) do
      {:ok, network_id} ->
        {:noreply, %{state | network_id: network_id}}

      {:error, reason} ->
        require Logger
        Logger.error("[zigbee] bootstrap failed: #{inspect(reason)}")
        Registry.set_status(%{connection: {:error, reason}, last_error: inspect(reason)})
        {:noreply, state}
    end
  end

  def handle_info(:permit_join_expired, state) do
    Registry.set_permit_join(nil)
    {:noreply, %{state | permit_join_timer: nil}}
  end

  @impl true
  def handle_call(:status, _from, state) do
    registry = Registry.get_status()
    devices = Devices.list_devices()
    events = Devices.list_recent_events(20)
    {:reply, %{registry: registry, devices: devices, events: events}, state}
  end

  def handle_call({:bootstrap, opts}, _from, state) do
    case do_bootstrap(opts) do
      {:ok, network_id} ->
        {:reply, {:ok, :ready}, %{state | network_id: network_id}}

      {:error, _} = err ->
        {:reply, err, state}
    end
  end

  def handle_call({:permit_join, seconds}, _from, state) do
    params = Types.encode_u8(seconds)

    case Session.command(:permit_joining, params) do
      {:ok, <<0>>} ->
        until = DateTime.add(DateTime.utc_now(), seconds, :second)
        Registry.set_permit_join(until)

        if state.permit_join_timer, do: Process.cancel_timer(state.permit_join_timer)

        timer = Process.send_after(self(), :permit_join_expired, seconds * 1000)
        Devices.record_event(:permit_join, %{seconds: seconds})

        require Logger
        Logger.info("[zigbee] permit join enabled for #{seconds}s")

        {:reply, {:ok, until}, %{state | permit_join_timer: timer}}

      {:ok, <<status>>} ->
        {:reply, {:error, {:permit_join_failed, status}}, state}

      {:error, reason} ->
        {:reply, {:error, reason}, state}
    end
  end

  def handle_call({:restore_backup, json}, _from, state) do
    with {:ok, normalized} <- Restore.run(json),
         {:ok, network} <- persist_network(normalized, normalized) do
      Registry.set_status(%{
        network_state: :joined,
        pan_id: network.pan_id,
        channel: network.channel
      })

      {:reply, {:ok, network}, %{state | network_id: network.id}}
    else
      err -> {:reply, err, state}
    end
  end

  @impl true
  def handle_cast({:join_event, event}, state) do
    network_id = state.network_id || active_network_id()

    attrs = %{
      ieee_address: event.ieee_address,
      nwk_address: event.nwk_address,
      network_id: network_id,
      last_seen_at: DateTime.utc_now() |> DateTime.truncate(:second),
      join_state: "joined"
    }

    case Devices.upsert_device(attrs) do
      {:ok, device} ->
        payload = %{
          ieee: Devices.format_ieee(device.ieee_address),
          nwk: device.nwk_address,
          type: event.type
        }

        Devices.record_event(:join, payload, device.id)
        Phoenix.PubSub.broadcast(Cribzy.PubSub, "zigbee:events", {:device_joined, device})

        require Logger

        Logger.info(
          "[zigbee] device joined ieee=#{payload.ieee} nwk=0x#{Integer.to_string(device.nwk_address || 0, 16)} type=#{event.type}"
        )

      {:error, reason} ->
        require Logger

        Logger.error(
          "[zigbee] failed to save device: #{inspect(reason)} attrs=#{inspect(attrs)}"
        )
    end

    {:noreply, state}
  end

  def handle_cast({:message, %{type: :device_annce} = message}, state) do
    event = %{
      type: :device_annce,
      ieee_address: message.ieee_address,
      nwk_address: message.nwk_address
    }

    handle_cast({:join_event, event}, state)
  end

  def handle_cast({:message, _message}, state), do: {:noreply, state}

  defp do_bootstrap(opts) do
    mode = opt(opts, :mode, :fresh)
    auto? = opt(opts, :auto, false)

    with :ok <- wait_for_connection(),
         {:ok, info} <- bootstrap_ezsp(),
         {:ok, network} <- ensure_network(mode, info, auto?) do
      Registry.set_status(%{
        connection: :connected,
        network_state: info.network_state,
        coordinator_ieee: info.eui64,
        ezsp_version: get_in(info.version, [:protocol]),
        pan_id: network && network.pan_id,
        channel: network && network.channel,
        last_error: nil
      })

      {:ok, network && network.id}
    else
      {:error, reason} = err ->
        Registry.set_status(%{connection: {:error, reason}, last_error: inspect(reason)})
        err
    end
  end

  defp bootstrap_ezsp do
    with :ok <- Connection.reset(),
         :ok <- wait_for_rstack(),
         {:ok, version_payload} <- Session.command(:version, Types.encode_u8(Session.ezsp_protocol_version())),
         <<protocol, _stack_type, stack_version::16-little, _rest::binary>> <- version_payload,
         {:ok, <<0>>} <- Session.command(:network_init),
         {:ok, eui_payload} <- Session.command(:get_eui64),
         <<eui64::64>> <- eui_payload,
         {:ok, <<network_status>>} <- Session.command(:network_state) do
      network_state = network_status_to_atom(network_status)

      {:ok,
       %{
         version: %{protocol: protocol, stack_version: stack_version},
         eui64: eui64,
         network_state: network_state
       }}
    end
  end

  defp ensure_network(:restore, _info, _auto?), do: {:error, :use_restore_backup_call}

  defp ensure_network(_mode, %{network_state: :joined} = info, _auto?) do
    case Devices.get_active_network() do
      nil ->
        with {:ok, params} <- fetch_network_parameters(),
             {:ok, network} <- persist_network(params, info) do
          {:ok, network}
        end

      network ->
        {:ok, network}
    end
  end

  defp ensure_network(_mode, _info, true) do
    case Devices.get_active_network() do
      %{} = network -> {:ok, network}
      nil -> form_fresh_network()
    end
  end

  defp ensure_network(:fresh, _info, _auto?) do
    form_fresh_network()
  end

  defp form_fresh_network do
    with {:ok, formed} <- Form.run(),
         {:ok, network} <- persist_network(formed, formed) do
      {:ok, network}
    end
  end

  defp persist_network(params, info) do
    coordinator_ieee =
      case info do
        %{eui64: eui} -> eui
        %{coordinator_ieee: eui} -> eui
        _ -> nil
      end

    backup =
      Backup.export(%{
        coordinator_ieee: coordinator_ieee,
        pan_id: params.pan_id,
        extended_pan_id: params.extended_pan_id,
        channel: params.channel,
        network_key: params.network_key
      })

    Devices.upsert_network(%{
      coordinator_ieee: coordinator_ieee,
      pan_id: params.pan_id,
      extended_pan_id: params.extended_pan_id,
      channel: params.channel,
      network_key: params.network_key,
      backup_json: backup,
      status: "active",
      ezsp_version: get_in(info, [:version, :protocol]),
      stack_version: get_in(info, [:version, :stack_version])
    })
  end

  defp fetch_network_parameters do
    case Session.command(:get_network_parameters) do
      {:ok, <<0, 1, rest::binary>>} ->
        {params, _} = Types.NetworkParameters.decode(rest)

        {:ok,
         %{
           pan_id: params.pan_id,
           extended_pan_id: Types.u64_to_binary(params.extended_pan_id),
           channel: params.radio_channel,
           network_key: :crypto.strong_rand_bytes(16)
         }}

      {:ok, <<status, _rest::binary>>} ->
        {:error, {:get_network_parameters_failed, status}}

      other ->
        other
    end
  end

  defp wait_for_connection(retries \\ 60) do
    if Connection.status() == :connected or retries == 0 do
      case Connection.status() do
        :connected -> :ok
        status -> {:error, {:not_connected, status}}
      end
    else
      Process.sleep(250)
      wait_for_connection(retries - 1)
    end
  end

  defp wait_for_rstack do
    receive do
      :noop -> :ok
    after
      300 -> :ok
    end

    :ok
  end

  defp network_status_to_atom(0), do: :no_network
  defp network_status_to_atom(1), do: :joining
  defp network_status_to_atom(2), do: :joined
  defp network_status_to_atom(3), do: :joined_unauthenticated
  defp network_status_to_atom(4), do: :leaving
  defp network_status_to_atom(other), do: {:unknown, other}

  defp active_network_id do
    case Devices.get_active_network() do
      nil -> nil
      network -> network.id
    end
  end

  defp opt(opts, key, default) when is_list(opts), do: Keyword.get(opts, key, default)
  defp opt(opts, key, default) when is_map(opts), do: Map.get(opts, key, default)
  defp opt(_opts, _key, default), do: default
end
