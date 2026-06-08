defmodule Cribzy.Zigbee.MockTransport do
  @moduledoc false
  use GenServer

  alias Cribzy.Zigbee.ASH.Frame, as: ASHFrame
  alias Cribzy.Zigbee.EZSP.{Commands, Frame, Types}

  @coordinator_eui 0x00124B0022AABBCCDD

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  def open(_port \\ nil), do: GenServer.call(__MODULE__, :open)
  def close, do: GenServer.call(__MODULE__, :close)
  def write(data), do: GenServer.cast(__MODULE__, {:write, data})
  def status, do: GenServer.call(__MODULE__, :status)

  @impl true
  def init(_opts) do
    {:ok, %{status: :closed, buffer: <<>>, network_formed: false}}
  end

  @impl true
  def handle_call(:open, _from, state), do: {:reply, :ok, %{state | status: :open}}

  def handle_call(:close, _from, state),
    do: {:reply, :ok, %{state | status: :closed, buffer: <<>>}}

  def handle_call(:status, _from, state), do: {:reply, state.status, state}

  @impl true
  def handle_cast({:write, data}, state) do
    buffer = state.buffer <> data
    {frames, rest} = ASHFrame.extract_frames(buffer)

    new_state =
      Enum.reduce(frames, %{state | buffer: rest}, fn frame, st ->
        handle_frame(frame, st)
      end)

    {:noreply, new_state}
  end

  defp handle_frame(%ASHFrame.Rst{}, state) do
    send_ash(%ASHFrame.RStack{version: 0x02, reset_code: 0x02})
    state
  end

  defp handle_frame(%ASHFrame.Data{payload: ezsp, frm_num: frm_num}, state) do
    {seq, frame_id, _payload} = Frame.decode(ezsp)
    {response, new_state} = mock_response(seq, frame_id, state)

    send_ash(%ASHFrame.Ack{ack_num: rem(frm_num + 1, 8), res: 0, ncp_ready: 0})

    if response do
      send_ash(%ASHFrame.Data{frm_num: 0, re_tx: false, ack_num: 0, payload: response})
    end

    new_state
  end

  defp handle_frame(_frame, state), do: state

  defp mock_response(seq, frame_id, state) do
    body =
      cond do
        frame_id == Commands.id(:version) ->
          {<<8, 2, 0, 0::16-little>>, state}

        frame_id == Commands.id(:network_init) ->
          {<<0>>, state}

        frame_id == Commands.id(:network_state) ->
          status = if state.network_formed, do: 2, else: 0
          {<<status>>, state}

        frame_id == Commands.id(:get_eui64) ->
          {Types.encode_eui64(@coordinator_eui), state}

        frame_id == Commands.id(:form_network) ->
          {<<0>>, %{state | network_formed: true}}

        frame_id == Commands.id(:set_initial_security_state) ->
          {<<0>>, state}

        frame_id == Commands.id(:permit_joining) ->
          {<<0>>, state}

        frame_id == Commands.id(:set_policy) ->
          {<<0>>, state}

        frame_id == Commands.id(:get_network_parameters) ->
          params = Types.NetworkParameters.default(15)
          {<<0, 1>> <> Types.NetworkParameters.encode(params), state}

        true ->
          {nil, state}
      end

    case body do
      {nil, st} -> {nil, st}
      {payload, st} -> {<<seq, 0, 1>> <> Types.encode_u16_le(frame_id) <> payload, st}
    end
  end

  defp send_ash(frame) do
    send(Cribzy.Zigbee.ASH.Connection, {:uart_data, ASHFrame.encode(frame)})
  end
end
