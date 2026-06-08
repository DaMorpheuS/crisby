defmodule Cribzy.Zigbee.ASH.Connection do
  @moduledoc false
  use GenServer

  alias Cribzy.Zigbee.{Config, MockTransport, SerialPort}
  alias Cribzy.Zigbee.ASH.Frame

  @ack_timeout_ms 1_600
  @max_retries 5
  @name __MODULE__

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: Keyword.get(opts, :name, @name))
  end

  def reset do
    GenServer.call(@name, :reset, 10_000)
  end

  def send_ezsp(payload, timeout \\ 5_000) do
    GenServer.call(@name, {:send_ezsp, payload}, timeout)
  end

  def status do
    GenServer.call(@name, :status)
  end

  @impl true
  def init(_opts) do
    state = %{
      status: :disconnected,
      buffer: <<>>,
      tx_seq: 0,
      rx_seq: 0,
      pending: %{},
      reset_code: nil,
      transport: transport_module()
    }

    if Config.enabled?() do
      send(self(), :connect)
    end

    {:ok, state}
  end

  @impl true
  def handle_info(:connect, state) do
    transport = state.transport

    case transport.open(Config.serial_port()) do
      :ok ->
        {:ok, new_state} = reset_ncp(state)
        {:noreply, %{new_state | status: :connecting}}

      {:error, reason} ->
        schedule_reconnect(reason)
        {:noreply, %{state | status: {:error, reason}}}
    end
  end

  def handle_info({:uart_data, data}, state) do
    if Config.trace?(), do: trace(:rx, data)

    buffer = state.buffer <> data
    {frames, rest} = Frame.extract_frames(buffer)

    new_state =
      Enum.reduce(frames, %{state | buffer: rest}, &handle_incoming_frame/2)

    {:noreply, new_state}
  end

  def handle_info({:DOWN, _ref, :process, _pid, _reason}, state) do
    schedule_reconnect(:transport_down)
    {:noreply, %{state | status: :disconnected}}
  end

  def handle_info({:reconnect, _reason}, state) do
    handle_info(:connect, state)
  end

  def handle_info({:ack_timeout, frm_num, ref, attempt}, %{pending: pending} = state) do
    case Map.get(pending, frm_num) do
      %{ref: ^ref, from: _from, payload: payload, retries: retries} = entry
        when attempt <= @max_retries ->
        Process.cancel_timer(entry.timer)

        data_frame = %Frame.Data{
          frm_num: frm_num,
          re_tx: true,
          ack_num: state.rx_seq,
          payload: payload
        }

        encoded = Frame.encode(data_frame)
        transport(state).write(encoded)

        timer =
          Process.send_after(self(), {:ack_timeout, frm_num, ref, attempt + 1}, @ack_timeout_ms)

        pending =
          Map.put(pending, frm_num, %{entry | timer: timer, retries: retries + 1})

        {:noreply, %{state | pending: pending}}

      %{ref: ^ref, from: from} ->
        GenServer.reply(from, {:error, :ack_timeout})
        {:noreply, %{state | pending: Map.delete(pending, frm_num), status: {:error, :ack_timeout}}}

      _ ->
        {:noreply, state}
    end
  end

  @impl true
  def handle_call(:reset, _from, state) do
    {:ok, new_state} = reset_ncp(state)
    {:reply, :ok, new_state}
  end

  def handle_call({:send_ezsp, payload}, from, state) do
    frm_num = state.tx_seq
    ack_num = state.rx_seq

    data_frame = %Frame.Data{
      frm_num: frm_num,
      re_tx: false,
      ack_num: ack_num,
      payload: payload
    }

    encoded = Frame.encode(data_frame)
    if Config.trace?(), do: trace(:tx, encoded)

    case transport(state).write(encoded) do
      :ok ->
        ref = make_ref()

        timer = Process.send_after(self(), {:ack_timeout, frm_num, ref, 1}, @ack_timeout_ms)

        pending =
          Map.put(state.pending, frm_num, %{
            from: from,
            payload: payload,
            ref: ref,
            timer: timer,
            retries: 1
          })

        {:noreply, %{state | tx_seq: rem(frm_num + 1, 8), pending: pending}}

      {:error, reason} ->
        {:reply, {:error, reason}, state}
    end
  end

  def handle_call(:status, _from, state) do
    {:reply, state.status, state}
  end

  defp handle_incoming_frame(%Frame.RStack{reset_code: code}, state) do
    %{state | reset_code: code, tx_seq: 0, rx_seq: 0, status: :connected}
  end

  defp handle_incoming_frame(%Frame.Error{reset_code: code}, state) do
    %{state | reset_code: code, status: {:error, {:ncp_failed, code}}}
  end

  defp handle_incoming_frame(%Frame.Ack{ack_num: ack_num}, state) do
    complete_pending_acks(state, ack_num)
  end

  defp handle_incoming_frame(%Frame.Nak{ack_num: ack_num}, state) do
    complete_pending_acks(state, ack_num)
  end

  defp handle_incoming_frame(%Frame.Data{frm_num: frm_num, payload: payload}, state) do
    new_rx =
      if frm_num == state.rx_seq do
        rem(state.rx_seq + 1, 8)
      else
        state.rx_seq
      end

    ack = %Frame.Ack{ack_num: new_rx, res: 0, ncp_ready: 0}
    transport(state).write(Frame.encode(ack))

    Cribzy.Zigbee.EZSP.Session.incoming(payload)

    %{state | rx_seq: new_rx}
  end

  defp handle_incoming_frame(_frame, state), do: state

  defp complete_pending_acks(state, ack_num) do
    pending =
      Enum.reduce(state.pending, state.pending, fn {frm_num, entry}, acc ->
        expected = rem(frm_num + 1, 8)

        if expected == ack_num or rem(ack_num - frm_num + 8, 8) <= 1 do
          Process.cancel_timer(entry.timer)
          GenServer.reply(entry.from, :ok)
          Map.delete(acc, frm_num)
        else
          acc
        end
      end)

    %{state | pending: pending}
  end

  defp reset_ncp(state) do
    transport(state).write(Frame.encode(%Frame.Rst{}))
    {:ok, state}
  end

  defp schedule_reconnect(reason) do
    Process.send_after(self(), {:reconnect, reason}, 5_000)
  end

  defp transport(%{transport: mod}), do: mod
  defp transport_module, do: if(Config.mock?(), do: MockTransport, else: SerialPort)

  defp trace(dir, data) do
    hex = Base.encode16(data, case: :lower)
    require Logger
    Logger.debug("[zigbee ash #{dir}] #{hex}")
  end
end
