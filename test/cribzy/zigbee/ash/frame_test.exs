defmodule Cribzy.Zigbee.ASH.FrameTest do
  use ExUnit.Case, async: true

  alias Cribzy.Zigbee.ASH.{CRC, Frame, Randomize}

  test "CRC matches XMODEM reference for control byte" do
    assert CRC.compute(<<0x00>>) == <<0xE1, 0xF0>>
  end

  test "randomize is symmetric" do
    data = <<0x01, 0x00, 0x00, 0x02>>
    assert Randomize.derandomize(Randomize.randomize(data)) == data
  end

  test "encode and decode RST/RSTACK roundtrip" do
    rstack = %Frame.RStack{version: 0x02, reset_code: 0x02}
    encoded = Frame.encode(rstack)

    assert String.ends_with?(Base.encode16(encoded), "7E")

    {frames, rest} = Frame.extract_frames(encoded)
    assert rest == <<>>
    assert [%Frame.RStack{version: 0x02, reset_code: 0x02}] = frames
  end

  test "encode and decode ACK frame" do
    ack = %Frame.Ack{ack_num: 1, res: 0, ncp_ready: 0}
    encoded = Frame.encode(ack)
    {frames, _} = Frame.extract_frames(encoded)
    assert [%Frame.Ack{ack_num: 1}] = frames
  end

  test "extract_frames ignores bootloader noise before RSTACK" do
    data =
      <<0xFE, 0xFF, 0xFE, 0x60, 0x01, 0x00, 0x00, 0x50, 0x08, 0x88, 0x08, 0x08, 0x48, 0x00,
        0x20, 0x45, 0x02, 0x00, 0x00, 0x1A, 0xC1, 0x02, 0x0B, 0x0A, 0x52, 0x7E>>

    {frames, rest} = Frame.extract_frames(data)
    assert rest == <<>>
    assert [%Frame.RStack{version: 0x02, reset_code: 0x0B}] = frames
  end

  test "encode and decode DATA frame with payload" do
    payload = <<0x00, 0x00, 0x00, 0x08>>
    data = %Frame.Data{frm_num: 0, re_tx: false, ack_num: 0, payload: payload}
    encoded = Frame.encode(data)
    {frames, _} = Frame.extract_frames(encoded)
    assert [%Frame.Data{payload: ^payload}] = frames
  end
end
