defmodule Cribzy.Zigbee.Registry do
  @moduledoc false
  use GenServer

  @name __MODULE__

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: @name)
  end

  def get_status do
    GenServer.call(@name, :get_status)
  end

  def set_status(status) do
    GenServer.cast(@name, {:set_status, status})
  end

  def set_permit_join(until) do
    GenServer.cast(@name, {:set_permit_join, until})
  end

  @impl true
  def init(_opts) do
    {:ok,
     %{
       connection: :disconnected,
       network_state: :unknown,
       permit_join_until: nil,
       coordinator_ieee: nil,
       ezsp_version: nil,
       pan_id: nil,
       channel: nil,
       last_error: nil
     }}
  end

  @impl true
  def handle_call(:get_status, _from, state), do: {:reply, state, state}

  @impl true
  def handle_cast({:set_status, attrs}, state) when is_map(attrs) do
    {:noreply, Map.merge(state, attrs)}
  end

  def handle_cast({:set_permit_join, until}, state) do
    {:noreply, %{state | permit_join_until: until}}
  end
end
