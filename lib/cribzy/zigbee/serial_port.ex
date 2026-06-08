defmodule Cribzy.Zigbee.SerialPort do
  @moduledoc false
  use GenServer

  alias Cribzy.Zigbee.Config

  @name __MODULE__

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: Keyword.get(opts, :name, @name))
  end

  def open(port \\ nil) do
    GenServer.call(@name, {:open, port})
  end

  def close do
    GenServer.call(@name, :close)
  end

  def write(data) do
    GenServer.call(@name, {:write, data})
  end

  def status do
    GenServer.call(@name, :status)
  end

  @impl true
  def init(_opts) do
    case Circuits.UART.start_link() do
      {:ok, uart} ->
        {:ok, %{uart: uart, ref: nil, status: :closed, device: nil}}

      {:error, reason} ->
        {:stop, reason}
    end
  end

  @impl true
  def handle_call({:open, _port}, _from, %{status: :open} = state) do
    {:reply, :ok, state}
  end

  def handle_call({:open, port}, _from, state) do
    device = port || Config.serial_port()

    if is_nil(device) do
      {:reply, {:error, :no_port}, state}
    else
      opts =
        Config.uart_opts()
        |> Keyword.put(:active, true)
        |> Keyword.put(:flow_control, Config.flow_control())

      case Circuits.UART.open(state.uart, device, opts) do
        :ok ->
          drain_uart(state.uart)
          Process.sleep(400)
          ref = Process.monitor(state.uart)
          {:reply, :ok, %{state | ref: ref, status: :open, device: device}}

        {:error, reason} ->
          {:reply, {:error, reason}, state}
      end
    end
  end

  def handle_call(:close, _from, state) do
    _ = Circuits.UART.close(state.uart)
    demonitor(state.ref)
    {:reply, :ok, %{state | status: :closed, ref: nil, device: nil}}
  end

  def handle_call({:write, _data}, _from, %{status: :closed} = state) do
    {:reply, {:error, :closed}, state}
  end

  def handle_call({:write, data}, _from, state) do
    :ok = Circuits.UART.write(state.uart, data)
    {:reply, :ok, state}
  end

  def handle_call(:status, _from, state) do
    {:reply, state.status, state}
  end

  @impl true
  def handle_info({:circuits_uart, _id, {:error, reason}}, state) do
    require Logger
    Logger.warning("[zigbee uart] error: #{inspect(reason)}")
    {:noreply, state}
  end

  def handle_info({:circuits_uart, _id, data}, state) when is_binary(data) do
    send(Cribzy.Zigbee.ASH.Connection, {:uart_data, data})
    {:noreply, state}
  end

  def handle_info({:DOWN, ref, :process, _pid, _reason}, %{ref: ref} = state) do
    {:noreply, %{state | status: :closed, ref: nil, device: nil}}
  end

  def handle_info(_msg, state), do: {:noreply, state}

  defp demonitor(nil), do: :ok
  defp demonitor(ref), do: Process.demonitor(ref, [:flush])

  defp drain_uart(uart) do
    Enum.reduce(1..10, :ok, fn _, _ ->
      case Circuits.UART.read(uart, 100) do
        {:ok, <<>>} -> :ok
        {:ok, _} -> :more
        _ -> :ok
      end
    end)

    Circuits.UART.drain(uart)
  end
end
