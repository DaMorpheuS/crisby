defmodule Cribzy.Zigbee.IExHelpersTest do
  use ExUnit.Case, async: true

  alias Cribzy.Zigbee.IExHelpers

  test "diag returns ok without crashing when zigbee is disabled" do
    assert :ok = IExHelpers.diag()
  end

  test "snapshot returns a map" do
    assert %{ash: _, registry: _, devices: _, events: _} = IExHelpers.snapshot()
  end
end
